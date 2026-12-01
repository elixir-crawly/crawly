defmodule Crawly.Fetchers.Fetcher do
  @moduledoc """
  A behavior module for defining Crawly Fetchers

  A fetcher implements `fetch/2`, which takes a `Crawly.Request` and the
  fetcher's options, and returns `{:ok, %Crawly.Response{}}` or
  `{:error, reason}`. Use `Crawly.Response.new/2` to build the response, so
  the rest of Crawly does not depend on the HTTP client the fetcher uses.
  """

  @type t :: {module(), list()}

  @callback fetch(request, options) :: {:ok, response} | {:error, reason}
            when request: Crawly.Request.t(),
                 response: Crawly.Response.t(),
                 options: keyword(),
                 reason: term()
end
