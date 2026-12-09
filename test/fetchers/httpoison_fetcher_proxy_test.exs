defmodule Crawly.Fetchers.HTTPoisonFetcherProxyTest do
  @moduledoc """
  HTTPoisonFetcher with the `proxy:` and `proxy_auth:` request options, as
  set by `Crawly.Middlewares.RequestOptions`.

  Each test starts a local site (`Crawly.FetcherTestSite`) and a local proxy
  (`Crawly.FetcherTestProxy`). The proxy sends the test a
  `{:proxy_request, method, target}` message for every request it accepts,
  so the tests can check that a page really came through it.
  """
  use Crawly.TestCase, async: false

  alias Crawly.Fetchers.HTTPoisonFetcher
  alias Crawly.FetcherTestProxy
  alias Crawly.FetcherTestSite

  # The test site's certificate is self-signed.
  @accept_self_signed [ssl: [verify: :verify_none]]

  describe "a proxy without authentication" do
    setup do
      {site, site_url} = FetcherTestSite.start(__MODULE__.Site)
      proxy = FetcherTestProxy.start()

      on_exit(fn ->
        FetcherTestSite.stop(site)
        FetcherTestProxy.stop(proxy)
      end)

      %{site_url: site_url, proxy: proxy}
    end

    test "fetches the page through a proxy given as a URL", %{
      site_url: site_url,
      proxy: proxy
    } do
      url = site_url <> "/html"

      assert {:ok, response} = fetch(url, proxy: proxy.url)

      assert response.status_code == 200
      assert response.body =~ FetcherTestSite.html_title()
      assert_receive {:proxy_request, "GET", ^url}
    end

    test "fetches the page through a proxy given as {host, port}", %{
      site_url: site_url,
      proxy: proxy
    } do
      url = site_url <> "/html"

      assert {:ok, response} = fetch(url, proxy: {"127.0.0.1", proxy.port})

      assert response.status_code == 200
      assert response.body =~ FetcherTestSite.html_title()
      assert_receive {:proxy_request, "GET", ^url}
    end
  end

  describe "proxy authentication" do
    setup do
      {site, site_url} = FetcherTestSite.start(__MODULE__.Site)
      proxy = FetcherTestProxy.start(auth: {"crawly", "s3cret"})

      on_exit(fn ->
        FetcherTestSite.stop(site)
        FetcherTestProxy.stop(proxy)
      end)

      %{site_url: site_url, proxy: proxy}
    end

    test "fetches the page with the right proxy_auth credentials", %{
      site_url: site_url,
      proxy: proxy
    } do
      url = site_url <> "/html"

      assert {:ok, response} =
               fetch(url, proxy: proxy.url, proxy_auth: {"crawly", "s3cret"})

      assert response.status_code == 200
      assert response.body =~ FetcherTestSite.html_title()
      assert_receive {:proxy_request, "GET", ^url}
    end

    test "gets 407 from the proxy with wrong credentials", %{
      site_url: site_url,
      proxy: proxy
    } do
      url = site_url <> "/html"

      assert {:ok, response} =
               fetch(url, proxy: proxy.url, proxy_auth: {"crawly", "wrong"})

      assert response.status_code == 407
      refute response.body =~ FetcherTestSite.html_title()
      refute_received {:proxy_request, _method, _target}
    end

    test "gets 407 from the proxy without credentials", %{
      site_url: site_url,
      proxy: proxy
    } do
      url = site_url <> "/html"

      assert {:ok, response} = fetch(url, proxy: proxy.url)

      assert response.status_code == 407
      refute_received {:proxy_request, _method, _target}
    end
  end

  describe "https pages through a proxy (CONNECT)" do
    setup do
      {site, site_url} = FetcherTestSite.start_https(__MODULE__.HttpsSite)
      proxy = FetcherTestProxy.start()
      auth_proxy = FetcherTestProxy.start(auth: {"crawly", "s3cret"})

      on_exit(fn ->
        FetcherTestSite.stop(site)
        FetcherTestProxy.stop(proxy)
        FetcherTestProxy.stop(auth_proxy)
      end)

      # A CONNECT request names only the host and port: "127.0.0.1:4443".
      site_host_and_port = URI.parse(site_url).authority

      %{
        site_url: site_url,
        site_host_and_port: site_host_and_port,
        proxy: proxy,
        auth_proxy: auth_proxy
      }
    end

    test "tunnels the request through the proxy", %{
      site_url: site_url,
      site_host_and_port: site_host_and_port,
      proxy: proxy
    } do
      assert {:ok, response} =
               fetch(
                 site_url <> "/html",
                 [proxy: proxy.url] ++ @accept_self_signed
               )

      assert response.status_code == 200
      assert response.body =~ FetcherTestSite.html_title()

      assert_receive {:proxy_request, "CONNECT", ^site_host_and_port}
    end

    test "authenticates the CONNECT request with proxy_auth", %{
      site_url: site_url,
      site_host_and_port: site_host_and_port,
      auth_proxy: auth_proxy
    } do
      options =
        [proxy: auth_proxy.url, proxy_auth: {"crawly", "s3cret"}] ++
          @accept_self_signed

      assert {:ok, response} = fetch(site_url <> "/html", options)

      assert response.status_code == 200
      assert response.body =~ FetcherTestSite.html_title()

      assert_receive {:proxy_request, "CONNECT", ^site_host_and_port}
    end

    test "returns an error when the CONNECT credentials are wrong", %{
      site_url: site_url,
      auth_proxy: auth_proxy
    } do
      options =
        [proxy: auth_proxy.url, proxy_auth: {"crawly", "wrong"}] ++
          @accept_self_signed

      assert {:error, %HTTPoison.Error{reason: :proxy_auth_required}} =
               fetch(site_url <> "/html", options)

      refute_received {:proxy_request, _method, _target}
    end
  end

  describe "a slow proxy" do
    setup do
      {site, site_url} = FetcherTestSite.start(__MODULE__.Site)
      # The proxy waits one second before handling each request.
      proxy = FetcherTestProxy.start(delay: 1_000)

      on_exit(fn ->
        FetcherTestSite.stop(site)
        FetcherTestProxy.stop(proxy)
      end)

      %{site_url: site_url, proxy: proxy}
    end

    test "returns a timeout error when the proxy is slower than recv_timeout",
         %{
           site_url: site_url,
           proxy: proxy
         } do
      assert {:error, %HTTPoison.Error{reason: :timeout}} =
               fetch(site_url <> "/html", proxy: proxy.url, recv_timeout: 200)
    end

    test "returns the page when recv_timeout allows for the slow proxy", %{
      site_url: site_url,
      proxy: proxy
    } do
      url = site_url <> "/html"

      assert {:ok, response} = fetch(url, proxy: proxy.url, recv_timeout: 3_000)

      assert response.status_code == 200
      assert response.body =~ FetcherTestSite.html_title()
      assert_receive {:proxy_request, "GET", ^url}
    end
  end

  describe "a slow site behind a proxy" do
    setup do
      {site, site_url} = FetcherTestSite.start(__MODULE__.Site)
      proxy = FetcherTestProxy.start()

      on_exit(fn ->
        FetcherTestSite.stop(site)
        FetcherTestProxy.stop(proxy)
      end)

      %{site_url: site_url, proxy: proxy}
    end

    test "returns a timeout error when the site is slower than recv_timeout", %{
      site_url: site_url,
      proxy: proxy
    } do
      url = site_url <> "/slow?ms=1000"

      assert {:error, %HTTPoison.Error{reason: :timeout}} =
               fetch(url, proxy: proxy.url, recv_timeout: 200)

      # The request reached the proxy; it was the site that was too slow.
      assert_receive {:proxy_request, "GET", ^url}
    end

    test "returns the page when the site answers within recv_timeout", %{
      site_url: site_url,
      proxy: proxy
    } do
      url = site_url <> "/slow?ms=100"

      assert {:ok, response} = fetch(url, proxy: proxy.url, recv_timeout: 2_000)

      assert response.status_code == 200
      assert response.body =~ "Finally"
      assert_receive {:proxy_request, "GET", ^url}
    end
  end

  defp fetch(url, options) do
    url
    |> Crawly.Request.new([], options)
    |> HTTPoisonFetcher.fetch([])
  end
end
