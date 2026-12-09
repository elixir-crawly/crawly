defmodule Crawly.FetcherTestProxy do
  @moduledoc """
  A small HTTP proxy for fetcher tests, built on plain TCP sockets.

  It understands the two kinds of requests clients send to an HTTP proxy:

    * `GET http://host:port/path` - for `http://` pages. The proxy sends
      `GET /path` to the target and copies the response back.
    * `CONNECT host:port` - for `https://` pages. The proxy connects to the
      target, answers `200 Connection Established` and then copies bytes
      both ways. TLS runs between the client and the target; the proxy never
      sees the page.

  Options for `start/1`:

    * `:auth` - `{user, password}`. Requests without matching
      `Proxy-Authorization: Basic ...` credentials get
      `407 Proxy Authentication Required`.
    * `:delay` - milliseconds to wait before handling each request, to
      simulate a slow proxy. Default `0`.

  For every request it accepts, the proxy sends a message to the process
  that started it (usually the test), so the test can check that a fetch
  really went through the proxy:

      {:proxy_request, method, target}

  For example `{:proxy_request, "GET", "http://127.0.0.1:4000/html"}` or
  `{:proxy_request, "CONNECT", "127.0.0.1:4443"}`. Requests refused with
  407 send no message.

  Example:

      proxy = FetcherTestProxy.start(auth: {"user", "secret"})
      # ... fetch with proxy: proxy.url, proxy_auth: {"user", "secret"} ...
      assert_receive {:proxy_request, "GET", "http://127.0.0.1:4000/html"}
      FetcherTestProxy.stop(proxy)
  """

  @doc """
  Starts the proxy on a free port.

  Returns a map with `:url` (for the `proxy:` option), `:port`, and the
  process `stop/1` needs.
  """
  def start(opts \\ []) do
    {:ok, listen_socket} =
      :gen_tcp.listen(0, [
        :binary,
        active: false,
        reuseaddr: true,
        ip: {127, 0, 0, 1}
      ])

    {:ok, port} = :inet.port(listen_socket)

    config = %{
      auth: Keyword.get(opts, :auth),
      delay: Keyword.get(opts, :delay, 0),
      # Where to send the {:proxy_request, ...} messages.
      test_pid: self()
    }

    acceptor = spawn(fn -> accept_loop(listen_socket, config) end)
    :ok = :gen_tcp.controlling_process(listen_socket, acceptor)

    %{url: "http://127.0.0.1:#{port}", port: port, acceptor: acceptor}
  end

  @doc "Stops the proxy and frees its port."
  def stop(proxy) do
    Process.exit(proxy.acceptor, :kill)
  end

  # ---------------------------------------------------------------------------
  # Accepting connections: one process per client connection.
  # ---------------------------------------------------------------------------

  defp accept_loop(listen_socket, config) do
    {:ok, client} = :gen_tcp.accept(listen_socket)

    handler = spawn(fn -> handle_connection(client, config) end)
    :ok = :gen_tcp.controlling_process(client, handler)
    send(handler, :socket_ready)

    accept_loop(listen_socket, config)
  end

  defp handle_connection(client, config) do
    # Wait until the acceptor has handed the socket over to this process.
    receive do
      :socket_ready -> :ok
    end

    Process.sleep(config.delay)

    case read_request(client) do
      {:ok, method, target, headers} ->
        if authorized?(headers, config.auth) do
          send(
            config.test_pid,
            {:proxy_request, method, target_to_string(target)}
          )

          serve(method, target, headers, client)
        else
          reply_proxy_auth_required(client)
        end

      {:error, _reason} ->
        :gen_tcp.close(client)
    end
  end

  # ---------------------------------------------------------------------------
  # Reading the request line and headers.
  # ---------------------------------------------------------------------------

  # Uses Erlang's built-in HTTP packet parser (`packet: :http_bin`), then
  # switches the socket back to raw bytes for everything after the headers.
  defp read_request(client) do
    :ok = :inet.setopts(client, packet: :http_bin)

    with {:ok, {:http_request, method, target, _version}} <-
           :gen_tcp.recv(client, 0, 5_000),
         {:ok, headers} <- read_headers(client, []) do
      :ok = :inet.setopts(client, packet: :raw)
      {:ok, to_string(method), target, headers}
    else
      other -> {:error, other}
    end
  end

  defp read_headers(client, headers) do
    case :gen_tcp.recv(client, 0, 5_000) do
      {:ok, {:http_header, _, name, _, value}} ->
        header = {String.downcase(to_string(name)), value}
        read_headers(client, [header | headers])

      {:ok, :http_eoh} ->
        {:ok, Enum.reverse(headers)}

      other ->
        {:error, other}
    end
  end

  # ---------------------------------------------------------------------------
  # Proxy authentication.
  # ---------------------------------------------------------------------------

  defp authorized?(_headers, nil), do: true

  defp authorized?(headers, {user, password}) do
    expected = "Basic " <> Base.encode64("#{user}:#{password}")

    case List.keyfind(headers, "proxy-authorization", 0) do
      {_, ^expected} -> true
      _ -> false
    end
  end

  defp reply_proxy_auth_required(client) do
    :gen_tcp.send(client, """
    HTTP/1.1 407 Proxy Authentication Required\r
    Proxy-Authenticate: Basic realm="crawly-test"\r
    Content-Length: 0\r
    Connection: close\r
    \r
    """)

    :gen_tcp.close(client)
  end

  # ---------------------------------------------------------------------------
  # Serving the two kinds of proxy requests.
  # ---------------------------------------------------------------------------

  # CONNECT 127.0.0.1:4443 - open a tunnel to the target.
  defp serve("CONNECT", {:scheme, host, port}, _headers, client) do
    case connect_to_target(host, String.to_integer(port)) do
      {:ok, target} ->
        :gen_tcp.send(client, "HTTP/1.1 200 Connection Established\r\n\r\n")
        copy_both_ways(client, target)

      {:error, reason} ->
        reply_bad_gateway(client, reason)
    end
  end

  # GET http://127.0.0.1:4000/html - send `GET /html` to the target.
  defp serve(method, {:absoluteURI, :http, host, port, path}, headers, client) do
    case connect_to_target(host, port) do
      {:ok, target} ->
        :gen_tcp.send(target, [
          "#{method} #{path} HTTP/1.1\r\n",
          for {name, value} <- headers, forward_header?(name) do
            "#{name}: #{value}\r\n"
          end,
          # Ask the target to close the connection after the response, so
          # copy_both_ways/2 knows when the response is complete.
          "connection: close\r\n",
          "\r\n"
        ])

        copy_both_ways(client, target)

      {:error, reason} ->
        reply_bad_gateway(client, reason)
    end
  end

  defp forward_header?(name) do
    name not in [
      "proxy-authorization",
      "proxy-connection",
      "connection",
      "keep-alive"
    ]
  end

  defp connect_to_target(host, port) do
    :gen_tcp.connect(to_charlist(host), port, [:binary, active: false], 5_000)
  end

  defp reply_bad_gateway(client, reason) do
    body = "Proxy could not reach the target: #{inspect(reason)}"

    :gen_tcp.send(client, [
      "HTTP/1.1 502 Bad Gateway\r\n",
      "Content-Length: #{byte_size(body)}\r\n",
      "Connection: close\r\n",
      "\r\n",
      body
    ])

    :gen_tcp.close(client)
  end

  # Copies bytes between the client and the target until either side closes
  # its connection.
  defp copy_both_ways(client, target) do
    :ok = :inet.setopts(client, active: :once)
    :ok = :inet.setopts(target, active: :once)

    receive do
      {:tcp, ^client, data} ->
        :gen_tcp.send(target, data)
        copy_both_ways(client, target)

      {:tcp, ^target, data} ->
        :gen_tcp.send(client, data)
        copy_both_ways(client, target)

      {:tcp_closed, _socket} ->
        :gen_tcp.close(client)
        :gen_tcp.close(target)
    after
      30_000 ->
        :gen_tcp.close(client)
        :gen_tcp.close(target)
    end
  end

  defp target_to_string({:scheme, host, port}), do: "#{host}:#{port}"

  defp target_to_string({:absoluteURI, scheme, host, port, path}),
    do: "#{scheme}://#{host}:#{port}#{path}"
end
