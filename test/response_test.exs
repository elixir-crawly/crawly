defmodule Crawly.ResponseTest do
  use ExUnit.Case, async: true

  alias Crawly.Response

  doctest Crawly.Response

  @response %Response{
    headers: [
      {"content-type", "text/html"},
      {"Set-Cookie", "a=1"},
      {"set-cookie", "b=2"},
      {"SET-COOKIE", "c=3"}
    ]
  }

  describe "get_header/3" do
    test "finds a header whatever the case of its name" do
      assert Response.get_header(@response, "Content-Type") == "text/html"
      assert Response.get_header(@response, "CONTENT-TYPE") == "text/html"
    end

    test "returns the first value of a repeated header" do
      assert Response.get_header(@response, "set-cookie") == "a=1"
    end

    test "returns the default when the header is missing" do
      assert Response.get_header(@response, "Location") == nil
      assert Response.get_header(@response, "Location", "/") == "/"
    end
  end

  describe "get_headers/2" do
    test "returns every value of a repeated header, in order" do
      assert Response.get_headers(@response, "Set-Cookie") == [
               "a=1",
               "b=2",
               "c=3"
             ]
    end

    test "returns an empty list when the header is missing" do
      assert Response.get_headers(@response, "Location") == []
    end
  end
end
