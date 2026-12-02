defmodule Crawly.Fetchers.HTTPoisonFetcherTest do
  use Crawly.TestCase, async: false

  alias Crawly.Fetchers.HTTPoisonFetcher

  describe "options passed to HTTPoison" do
    setup do
      :meck.new(HTTPoison, [:passthrough])

      test_pid = self()

      :meck.expect(HTTPoison, :get, fn url, _headers, options ->
        send(test_pid, {:options, options})
        {:ok, %HTTPoison.Response{status_code: 200, request_url: url}}
      end)

      on_exit(fn -> :meck.unload() end)
    end

    test "uses the default timeouts when the request sets none" do
      request = Crawly.Request.new("http://example.com")

      assert {:ok, %Crawly.Response{}} = HTTPoisonFetcher.fetch(request, [])
      assert_received {:options, options}
      assert options[:timeout] == 8_000
      assert options[:recv_timeout] == 5_000
    end

    test "request options override the defaults and are kept" do
      request =
        Crawly.Request.new("http://example.com", [],
          recv_timeout: 15_000,
          follow_redirect: true
        )

      assert {:ok, %Crawly.Response{}} = HTTPoisonFetcher.fetch(request, [])
      assert_received {:options, options}
      assert options[:timeout] == 8_000
      assert options[:recv_timeout] == 15_000
      assert options[:follow_redirect] == true
    end
  end

  describe "the response" do
    setup do
      :meck.new(HTTPoison, [:passthrough])
      on_exit(fn -> :meck.unload() end)
    end

    test "is a Crawly.Response built from the HTTPoison response" do
      :meck.expect(HTTPoison, :get, fn url, _headers, _options ->
        {:ok,
         %HTTPoison.Response{
           status_code: 201,
           body: "<html></html>",
           headers: [{"Content-Type", "text/html"}],
           request_url: url,
           request: %HTTPoison.Request{url: url}
         }}
      end)

      prev_response = %Crawly.Response{body: "previous page"}

      request =
        "http://example.com/page"
        |> Crawly.Request.new([{"User-Agent", "test"}])
        |> Map.put(:prev_response, prev_response)

      assert {:ok, response} = HTTPoisonFetcher.fetch(request, [])

      assert %Crawly.Response{
               status_code: 201,
               body: "<html></html>",
               headers: [{"Content-Type", "text/html"}],
               request_url: "http://example.com/page",
               request: %Crawly.Request{url: "http://example.com/page"}
             } = response

      assert response.request.headers == [{"User-Agent", "test"}]
      # The response must not keep the chain of previous pages alive.
      assert response.request.prev_response == nil
    end
  end

  test "gives up on a server that accepts the connection but never answers" do
    {:ok, listen} = :gen_tcp.listen(0, [:binary, active: false])
    {:ok, port} = :inet.port(listen)

    acceptor =
      spawn(fn ->
        {:ok, _socket} = :gen_tcp.accept(listen)
        Process.sleep(:infinity)
      end)

    :ok = :gen_tcp.controlling_process(listen, acceptor)
    on_exit(fn -> Process.exit(acceptor, :kill) end)

    request =
      Crawly.Request.new("http://127.0.0.1:#{port}/", [], recv_timeout: 300)

    assert {:error, %HTTPoison.Error{reason: :timeout}} =
             HTTPoisonFetcher.fetch(request, [])
  end
end
