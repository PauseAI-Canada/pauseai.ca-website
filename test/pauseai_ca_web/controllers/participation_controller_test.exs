defmodule PauseAiCaWeb.ParticipationControllerTest do
  use PauseAiCaWeb.ConnCase
  alias PauseAiCa.{Participation, Accounts, Repo}

  defp signup do
    {:ok, _} =
      Participation.request(
        %{
          "email" => "next-step@example.org",
          "name" => "Morgan",
          "location" => "H2X",
          "newsletter" => true
        },
        %{},
        fn _, token -> "https://example.org/confirm?token=#{token}" end
      )

    assert_receive {:email, mail}
    [_, token] = Regex.run(~r/confirm\?token=([^\s]+)/, mail.text_body)
    token
  end

  defp email_link(conn) do
    conn
    |> put_req_header("sec-fetch-user", "?1")
    |> put_req_header("sec-fetch-mode", "navigate")
    |> put_req_header("sec-fetch-dest", "document")
  end

  test "only a deliberate visit to a local offer triggers the browser submission", %{conn: conn} do
    {:ok, _} =
      Participation.request(
        %{
          "email" => "jamie@example.org",
          "name" => "Jamie",
          "location" => "H2X",
          "city" => "Montréal",
          "local_kind" => "help"
        },
        %{},
        fn action, token -> "https://example.org/#{action}?token=#{token}" end
      )

    assert_receive {:email, mail}
    [_, token] = Regex.run(~r/confirm\?token=([^\s]+)/, mail.text_body)

    for preview <- [
          conn,
          put_req_header(email_link(conn), "sec-purpose", "prefetch"),
          put_req_header(email_link(conn), "sec-fetch-dest", "iframe")
        ] do
      html = get(preview, "/participation/confirm", token: token) |> html_response(200)
      refute html =~ "confirm-volunteer.js"
      assert html =~ "participation-confirm"
    end

    assert get(email_link(conn), "/participation/confirm", token: token) |> html_response(200) =~
             "confirm-volunteer.js"

    assert Repo.one!(Participation.Request).state == "pending"

    assert post(conn, "/participation/confirm", token: token) |> html_response(200) =~
             "update your volunteer profile"

    assert post(conn, "/participation/confirm", token: token) |> html_response(200) =~
             "participation-invalid"

    assert Repo.one!(Participation.Request).state == "confirmed"
    refute Repo.exists?(PauseAiCa.Newsletters.Subscription)
    refute Accounts.get_user_by_email("jamie@example.org")
  end

  test "confirmation lists included and excluded choices; account offer creates and signs in only on POST",
       %{conn: conn} do
    token = signup()
    ready = get(email_link(conn), "/participation/confirm", token: token)
    html = html_response(ready, 200)
    refute html =~ "confirm-volunteer.js"
    assert html =~ "participation-choice-summary"
    assert html =~ "Included"
    assert html =~ "Not selected"
    refute Accounts.get_user_by_email("next-step@example.org")

    confirmed = post(recycle(ready), "/participation/confirm", token: token)
    html = html_response(confirmed, 200)
    assert html =~ "Create my account"
    refute Accounts.get_user_by_email("next-step@example.org")
    assert get_resp_header(confirmed, "cache-control") == ["no-store"]

    [offer] =
      html
      |> LazyHTML.from_document()
      |> LazyHTML.query("input[name=account_offer]")
      |> LazyHTML.attribute("value")

    invalid_phone =
      post(recycle(confirmed), "/participation/account",
        account_offer: offer,
        phone: "not a number",
        locale: "en"
      )

    assert html_response(invalid_phone, 200) =~ "Phone (optional)"
    refute Accounts.get_user_by_email("next-step@example.org")

    created =
      post(recycle(confirmed), "/participation/account",
        account_offer: offer,
        locale: "en",
        phone: "+1 613 555 0101"
      )

    assert redirected_to(created) == "/en/dashboard"
    assert get_session(created, :user_token)
    assert Accounts.get_user_by_email("next-step@example.org").fsa == "H2X"
    assert Accounts.get_user_by_email("next-step@example.org").phone == "+1 613 555 0101"
    refute_receive {:email, _}
  end

  test "change choices reopens a prefilled form and requires confirmation of an edit", %{
    conn: conn
  } do
    original_token = signup()
    request = Repo.one!(Participation.Request)
    edit_token = Participation.choices_token(request)
    page = get(conn, "/participation/edit", token: edit_token)
    html = html_response(page, 200)
    assert html =~ "participation-edit-form"
    assert html =~ "Morgan"
    assert html =~ "H2X"
    assert html =~ "First three characters"
    refute Repo.exists?(PauseAiCa.Newsletters.Subscription)

    saved =
      post(recycle(page), "/participation/edit",
        token: edit_token,
        choices: %{
          "name" => "Morgan Updated",
          "location" => "M5V",
          "newsletter" => "true",
          "account" => "false",
          "local" => "false"
        }
      )

    assert redirected_to(saved) == "/en/participate"
    assert_receive {:email, _}
    assert {:error, _} = Participation.confirm(original_token)
    refute Repo.exists?(PauseAiCa.Newsletters.Subscription)
  end

  test "no account can be created through an invented offer", %{conn: conn} do
    result = post(conn, "/participation/account", account_offer: "forged")
    assert html_response(result, 200) =~ "participation-invalid"
    assert Repo.aggregate(Accounts.User, :count) == 0
    refute get_session(result, :user_token)
  end
end
