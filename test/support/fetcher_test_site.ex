defmodule Crawly.FetcherTestSite do
  @moduledoc """
  A small local website for fetcher tests. Tests start it on a free port with
  `start/1` (HTTP) or `start_https/1` (HTTPS), so they need no network
  access.

  Pages:

    * `/html` - a 200 HTML page.
    * `/status/:code` - an HTML page with that status code.
    * `/json` - a JSON document.
    * `/cookies` - sets two cookies, as two separate `set-cookie` headers.
    * `/echo-headers` - returns the request headers as a JSON object.
    * `/redirect` - a 302 redirect to `/html`.
    * `/slow?ms=N` - answers after N milliseconds (default 2000).
  """
  use Plug.Router

  @html_title "Crawly fetcher test page"

  plug(:match)
  plug(:dispatch)

  @doc "Text that appears in the body of `/html`."
  def html_title, do: @html_title

  @doc """
  Starts the site on a free port. Returns `{ref, base_url}`; pass `ref` to
  `stop/1`.
  """
  def start(ref) do
    {:ok, _pid} =
      Plug.Cowboy.http(__MODULE__, [], ref: ref, port: 0, ip: {127, 0, 0, 1})

    {ref, "http://127.0.0.1:#{:ranch.get_port(ref)}"}
  end

  @doc """
  Starts the site over HTTPS on a free port. Returns `{ref, base_url}`; pass
  `ref` to `stop/1`.

  It uses the self-signed certificate in `test/fixtures/tls`, so clients
  must be told not to verify it, for example with
  `ssl: [verify: :verify_none]` for HTTPoison.
  """
  def start_https(ref) do
    tls_dir = Path.expand("../fixtures/tls", __DIR__)

    {:ok, _pid} =
      Plug.Cowboy.https(__MODULE__, [],
        ref: ref,
        port: 0,
        ip: {127, 0, 0, 1},
        certfile: Path.join(tls_dir, "cert.pem"),
        keyfile: Path.join(tls_dir, "key.pem")
      )

    {ref, "https://127.0.0.1:#{:ranch.get_port(ref)}"}
  end

  def stop(ref), do: Plug.Cowboy.shutdown(ref)

  get "/html" do
    html(conn, 200, @html_title)
  end

  get "/status/:code" do
    html(conn, String.to_integer(code), "Status #{code}")
  end

  get "/json" do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(200, ~s({"ok":true,"items":[1,2,3]}))
  end

  get "/cookies" do
    # put_resp_header/3 would replace the first cookie with the second.
    conn = %{
      conn
      | resp_headers: [
          {"set-cookie", "first=1; Path=/"},
          {"set-cookie", "second=2; Path=/"}
          | conn.resp_headers
        ]
    }

    html(conn, 200, "Cookies set")
  end

  get "/echo-headers" do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(200, JSON.encode!(Map.new(conn.req_headers)))
  end

  get "/redirect" do
    conn
    |> put_resp_header("location", "/html")
    |> html(302, "Redirecting")
  end

  get "/slow" do
    conn = fetch_query_params(conn)
    Process.sleep(String.to_integer(conn.query_params["ms"] || "2000"))
    html(conn, 200, "Finally")
  end

  match _ do
    html(conn, 404, "Not found")
  end

  defp html(conn, status, text) do
    conn
    |> put_resp_content_type("text/html")
    |> send_resp(status, "<html><body><h1>#{text}</h1></body></html>")
  end
end
