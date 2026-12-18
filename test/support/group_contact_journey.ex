defmodule PauseAiCaWeb.GroupContactJourney do
  @moduledoc false
  import ExUnit.Assertions
  import PhoenixTest
  import PhoenixTest.Playwright, only: [evaluate: 3]
  import PauseAiCa.AccountsFixtures
  alias PauseAiCa.Repo
  alias PauseAiCa.Participation.Request
  alias PauseAiCaWeb.AtddEvidence

  def actor(name, admin \\ false) do
    user_fixture() |> Ecto.Changeset.change(name: name, superadmin: admin) |> Repo.update!()
  end

  def login(conn, user) do
    {token, _} = generate_user_magic_link_token(user)

    conn
    |> visit("/users/log-in/#{token}?locale=en")
    |> click_button("Keep me logged in on this device")
    |> assert_path("/")
  end

  def request(group, name, email, locale, opts \\ []) do
    now = DateTime.utc_now()

    Repo.insert!(%Request{
      name: name,
      email: email,
      locale: locale,
      state: opts[:state] || "confirmed",
      local_kind: "waitlist",
      city: if(group, do: group.name, else: "Halifax"),
      context: if(group, do: %{"incubator_group_id" => group.id}, else: %{}),
      confirmed_at: if(opts[:state] != "pending", do: now),
      expires_at: DateTime.add(now, 86400),
      withdrawal_hash: :crypto.hash(:sha256, opts[:token] || :crypto.strong_rand_bytes(32))
    })
  end

  def tr(locale, key) do
    Gettext.with_locale(PauseAiCaWeb.Gettext, locale, fn ->
      Gettext.gettext(PauseAiCaWeb.Gettext, key)
    end)
  end

  def capture(browser, id, step, action, outcome, extra \\ %{}) do
    evaluate(browser, "document.documentElement.scrollWidth <= innerWidth", &assert(&1))
    filename = "#{id}-#{step}.png"
    browser = AtddEvidence.capture_full_page(browser, filename)

    AtddEvidence.record_step(
      filename,
      action,
      outcome,
      Map.merge(
        %{
          "scenario_id" => id,
          "step" => step,
          "page_html" => AtddEvidence.scrub_html(AtddEvidence.page_html(browser)),
          "fixture" => "Synthetic local database; no messages sent to volunteers"
        },
        extra
      )
    )

    browser
  end
end
