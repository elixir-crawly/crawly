defmodule Crawly.Response do
  @moduledoc """
  The response a fetcher returns for a `Crawly.Request`.

  Every fetcher returns `{:ok, %Crawly.Response{}}`, whatever HTTP client it
  uses, so spiders, parsers and middlewares do not depend on the client.

  Fields:

    * `:status_code` - the HTTP status code, for example `200`.
    * `:body` - the response body.
    * `:headers` - the response headers, as a list of `{name, value}` tuples.
    * `:request_url` - the URL that was requested.
    * `:request` - the `Crawly.Request` that was fetched. Its
      `:prev_response` is set to `nil`, so a response does not keep the
      pages that led to it in memory.
  """

  defstruct body: nil,
            headers: [],
            request: nil,
            request_url: nil,
            status_code: nil

  @type t :: %__MODULE__{
          body: term(),
          headers: [{String.t(), String.t()}],
          request: Crawly.Request.t() | nil,
          request_url: Crawly.Request.url(),
          status_code: integer()
        }

  @doc """
  Builds a response for `request`. `fields` sets `:status_code`, `:body`,
  `:headers` and, when it differs from the request's URL, `:request_url`.
  """
  @spec new(Crawly.Request.t(), Enumerable.t()) :: t()
  def new(request, fields \\ []) do
    struct!(
      %__MODULE__{
        request: Map.put(request, :prev_response, nil),
        request_url: request.url
      },
      fields
    )
  end
end
