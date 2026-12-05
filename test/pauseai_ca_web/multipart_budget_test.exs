defmodule PauseAiCaWeb.MultipartBudgetTest do
  use ExUnit.Case, async: true

  import Plug.Conn

  test "multipart framing and empty headers consume the request budget" do
    boundary = "budget-boundary"

    body =
      String.duplicate("--#{boundary}\r\n:\r\n\r\n\r\n", 20) <>
        "--#{boundary}--\r\n"

    conn =
      Plug.Test.conn(:post, "/", body)
      |> put_req_header("content-type", "multipart/form-data; boundary=#{boundary}")

    opts = Plug.Parsers.init(parsers: [:multipart], length: 64)

    assert_raise Plug.Parsers.RequestTooLargeError, fn ->
      Plug.Parsers.call(conn, opts)
    end
  end

  test "a small ordinary multipart form remains accepted" do
    boundary = "budget-boundary"

    body =
      "--#{boundary}\r\ncontent-disposition: form-data; name=\"message\"\r\n\r\nhello\r\n" <>
        "--#{boundary}--\r\n"

    conn =
      Plug.Test.conn(:post, "/", body)
      |> put_req_header("content-type", "multipart/form-data; boundary=#{boundary}")
      |> Plug.Parsers.call(Plug.Parsers.init(parsers: [:multipart], length: 256))

    assert conn.body_params == %{"message" => "hello"}
  end
end
