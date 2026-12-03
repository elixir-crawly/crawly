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

  @doc """
  Returns the value of the header `name`, or `default` if there is none.

  Header names are compared ignoring case, as HTTP requires: servers using
  HTTP/2 send them in lower case. If the header appears more than once, the
  first value is returned; use `get_headers/2` for all of them.

      iex> response = %Crawly.Response{headers: [{"content-type", "text/html"}]}
      iex> Crawly.Response.get_header(response, "Content-Type")
      "text/html"
  """
  @spec get_header(t(), String.t(), default) :: String.t() | default
        when default: term()
  def get_header(%__MODULE__{} = response, name, default \\ nil) do
    case get_headers(response, name) do
      [value | _] -> value
      [] -> default
    end
  end

  @doc """
  Returns every value of the header `name`, in the order received, for
  headers that can repeat such as `Set-Cookie`. Header names are compared
  ignoring case.

      iex> response = %Crawly.Response{headers: [{"Set-Cookie", "a=1"}, {"set-cookie", "b=2"}]}
      iex> Crawly.Response.get_headers(response, "Set-Cookie")
      ["a=1", "b=2"]
  """
  @spec get_headers(t(), String.t()) :: [String.t()]
  def get_headers(%__MODULE__{headers: headers}, name) do
    name = String.downcase(name, :ascii)

    for {key, value} <- headers || [],
        String.downcase(to_string(key), :ascii) == name,
        do: value
  end
end
