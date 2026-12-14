defmodule Crawly.RequestTest do
  use ExUnit.Case, async: true

  alias Crawly.Middlewares.UniqueRequest

  test "rejects url: and spider: passed as a single keyword list" do
    url = "https://example.com/models"

    error =
      assert_raise ArgumentError, fn ->
        Crawly.Request.new(url: url, spider: ModelsToScrape)
      end

    assert error.message =~ "first argument must be a URL string"
    assert error.message =~ "Crawly.Request.new(url)"
    assert error.message =~ "spider: does not select a spider"
  end

  test "new/4 rejects a keyword list in the URL position" do
    assert_raise ArgumentError, ~r/first argument must be a URL string/, fn ->
      Crawly.Request.new([url: "https://example.com"], [], [], [UniqueRequest])
    end
  end

  test "leaves empty and non-keyword lists unchanged" do
    for url <- [[], ["https://example.com"]] do
      assert Crawly.Request.new(url).url == url
    end
  end

  test "preserves request fields and drops only the duplicate" do
    url = "https://example.com/models"
    headers = [{"Accept", "text/html"}]
    options = [recv_timeout: 5_000]
    middlewares = [UniqueRequest]

    request = Crawly.Request.new(url, headers, options, middlewares)

    assert request.url == url
    assert request.headers == headers
    assert request.options == options
    assert request.middlewares == middlewares
    assert {^request, state} = UniqueRequest.run(request, %{})
    assert {false, ^state} = UniqueRequest.run(request, state)
  end
end
