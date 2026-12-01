defmodule Crawly.Fetchers.CrawlyRenderServerTest do
  use Crawly.TestCase

  alias Crawly.Fetchers.CrawlyRenderServer

  test "throws an error when base_url is not set" do
    request = %{
      url: "https://example.com",
      headers: %{"User-Agent" => "Custom User Agent"},
      options: []
    }

    client_options = []

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert_raise RuntimeError, fn ->
          CrawlyRenderServer.fetch(request, client_options)
        end
      end)

    assert log =~
             "The base_url is not set. CrawlyRenderServer can't be used! Please set :base_url"
  end

  test "composes correct request to render server" do
    request = %{
      url: "https://example.com",
      headers: [{"User-Agent", "Custom User Agent"}],
      options: []
    }

    client_options = [base_url: "http://localhost:3000"]

    :meck.expect(HTTPoison, :post, fn base_url, body, headers, _options ->
      assert headers == [{"content-type", "application/json"}]
      assert base_url == "http://localhost:3000"

      body = JSON.decode!(body)
      assert "https://example.com" == body["url"]
      assert %{"User-Agent" => "Custom User Agent"} == body["headers"]
    end)

    CrawlyRenderServer.fetch(request, client_options)
  end

  test "returns a Crawly.Response built from the render server reply" do
    request = Crawly.Request.new("https://example.com")

    :meck.expect(HTTPoison, :post, fn _base_url, _body, _headers, _options ->
      {:ok,
       %HTTPoison.Response{
         status_code: 200,
         body:
           JSON.encode!(%{
             page: "<html>rendered</html>",
             status: 200,
             headers: %{"content-type" => "text/html"}
           })
       }}
    end)

    assert {:ok,
            %Crawly.Response{
              status_code: 200,
              body: "<html>rendered</html>",
              headers: [{"content-type", "text/html"}],
              request_url: "https://example.com",
              request: %Crawly.Request{url: "https://example.com"}
            }} =
             CrawlyRenderServer.fetch(request,
               base_url: "http://localhost:3000"
             )
  end
end
