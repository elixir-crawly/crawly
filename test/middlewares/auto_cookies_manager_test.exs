defmodule Middlewares.AutoCookiesManagertest do
  use ExUnit.Case, async: false

  test "Cookies are not added when there is no prev_response data" do
    req = Crawly.Request.new("http://example.com")
    middlewares = [Crawly.Middlewares.AutoCookiesManager]

    {new_request, _state} = Crawly.Utils.pipe(middlewares, req, %{})

    assert [] == new_request.headers
  end

  test "Cookies are not added when there is no set cookie in prev response" do
    prev_response = %Crawly.Response{
      body: "test",
      headers: [
        {"Date", "Wed, 26 Feb 2020 21:06:52 GMT"},
        {"Content-Type", "text/html;charset=utf-8"},
        {"Transfer-Encoding", "chunked"},
        {"Connection", "keep-alive"}
      ]
    }

    req =
      "http://example.com"
      |> Crawly.Request.new()
      |> Map.put(:prev_response, prev_response)

    middlewares = [Crawly.Middlewares.AutoCookiesManager]

    {new_request, _state} = Crawly.Utils.pipe(middlewares, req, %{})

    assert [] == new_request.headers
  end

  test "Cookies are taken into account" do
    prev_response = %Crawly.Response{
      body: "test",
      headers: [
        {"Set-Cookie", "bucket=desktop; Domain=.example.com; path=/;"},
        {"Set-Cookie", "OT_1073742440=72; SameSite=None; Secure"}
      ]
    }

    req =
      "http://example.com"
      |> Crawly.Request.new()
      |> Map.put(:prev_response, prev_response)

    middlewares = [Crawly.Middlewares.AutoCookiesManager]

    {new_request, _state} = Crawly.Utils.pipe(middlewares, req, %{})

    cookie = :proplists.get_value("Cookie", new_request.headers, [])

    assert Enum.sort(String.split(cookie, "; ")) ==
             Enum.sort(["bucket=desktop", "OT_1073742440=72"])
  end

  # HTTP/2 servers, and fetchers like CrawlyRenderServer, send header names
  # in lower case. Header names are case-insensitive (RFC 9110, section 5.1).
  test "Cookies are taken from lower-case set-cookie headers" do
    prev_response = %Crawly.Response{
      body: "test",
      headers: [
        {"set-cookie", "bucket=desktop; Domain=.example.com; path=/;"},
        {"SET-COOKIE", "OT_1073742440=72; SameSite=None; Secure"}
      ]
    }

    req =
      "http://example.com"
      |> Crawly.Request.new()
      |> Map.put(:prev_response, prev_response)

    middlewares = [Crawly.Middlewares.AutoCookiesManager]

    {new_request, _state} = Crawly.Utils.pipe(middlewares, req, %{})

    cookie = :proplists.get_value("Cookie", new_request.headers, nil)

    assert cookie,
           "expected a Cookie header, got: #{inspect(new_request.headers)}"

    assert Enum.sort(String.split(cookie, "; ")) ==
             Enum.sort(["bucket=desktop", "OT_1073742440=72"])
  end
end
