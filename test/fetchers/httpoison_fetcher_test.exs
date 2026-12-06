defmodule Crawly.Fetchers.HTTPoisonFetcherTest do
  use Crawly.TestCase, async: false

  alias Crawly.Fetchers.HTTPoisonFetcher
  alias Crawly.FetcherTestSite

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

  describe "fetching from a local site" do
    setup do
      {ref, base_url} = FetcherTestSite.start(__MODULE__.Site)
      on_exit(fn -> FetcherTestSite.stop(ref) end)
      %{base_url: base_url}
    end

    test "returns the page as a Crawly.Response", %{base_url: base_url} do
      url = base_url <> "/html"

      assert {:ok, %Crawly.Response{} = response} = fetch(url)
      assert response.status_code == 200
      assert response.body =~ FetcherTestSite.html_title()
      assert response.request_url == url

      assert Crawly.Utils.get_header(response.headers, "content-type") =~
               "text/html"
    end

    test "returns error statuses as responses, not errors", %{
      base_url: base_url
    } do
      for code <- [404, 500, 503] do
        assert {:ok, %Crawly.Response{status_code: ^code} = response} =
                 fetch(base_url <> "/status/#{code}")

        assert response.body =~ "Status #{code}"
      end
    end

    test "keeps every value of a repeated set-cookie header", %{
      base_url: base_url
    } do
      assert {:ok, response} = fetch(base_url <> "/cookies")

      cookies =
        for {name, value} <- response.headers,
            String.downcase(name) == "set-cookie",
            do: value

      assert Enum.sort(cookies) == ["first=1; Path=/", "second=2; Path=/"]
    end

    test "sends the request headers", %{base_url: base_url} do
      headers = [{"User-Agent", "Crawly test"}, {"X-Crawly-Test", "yes"}]

      assert {:ok, response} = fetch(base_url <> "/echo-headers", headers)

      echoed = JSON.decode!(response.body)
      assert echoed["user-agent"] == "Crawly test"
      assert echoed["x-crawly-test"] == "yes"
    end

    test "returns a JSON body unchanged", %{base_url: base_url} do
      assert {:ok, response} = fetch(base_url <> "/json")

      assert JSON.decode!(response.body) == %{
               "ok" => true,
               "items" => [1, 2, 3]
             }
    end

    test "does not follow redirects by default", %{base_url: base_url} do
      url = base_url <> "/redirect"

      assert {:ok, response} = fetch(url)
      assert response.status_code == 302
      assert response.request_url == url
      assert Crawly.Utils.get_header(response.headers, "location") == "/html"
    end

    test "returns a timeout error when the page is slower than recv_timeout",
         %{base_url: base_url} do
      assert {:error, %HTTPoison.Error{reason: :timeout}} =
               fetch(base_url <> "/slow?ms=1000", [], recv_timeout: 200)
    end

    test "returns a page that answers within recv_timeout", %{
      base_url: base_url
    } do
      assert {:ok, response} =
               fetch(base_url <> "/slow?ms=100", [], recv_timeout: 2_000)

      assert response.status_code == 200
      assert response.body =~ "Finally"
    end

    test "returns an error when the server cannot be reached" do
      # A port that was free a moment ago and has nothing listening.
      {:ok, socket} = :gen_tcp.listen(0, [])
      {:ok, port} = :inet.port(socket)
      :ok = :gen_tcp.close(socket)

      assert {:error, %HTTPoison.Error{}} =
               fetch("http://127.0.0.1:#{port}/html")
    end
  end

  describe "fetching from a local HTTPS site" do
    setup do
      {ref, base_url} = FetcherTestSite.start_https(__MODULE__.HttpsSite)
      on_exit(fn -> FetcherTestSite.stop(ref) end)
      %{base_url: base_url}
    end

    test "returns the page when told to accept the self-signed certificate",
         %{base_url: base_url} do
      url = base_url <> "/html"

      assert {:ok, response} =
               fetch(url, [], ssl: [verify: :verify_none])

      assert response.status_code == 200
      assert response.body =~ FetcherTestSite.html_title()
      assert response.request_url == url
    end

    test "returns an error when the certificate is verified", %{
      base_url: base_url
    } do
      assert {:error, %HTTPoison.Error{reason: {:tls_alert, _}}} =
               fetch(base_url <> "/html")
    end
  end

  defp fetch(url, headers \\ [], options \\ []) do
    url
    |> Crawly.Request.new(headers, options)
    |> HTTPoisonFetcher.fetch([])
  end
end
