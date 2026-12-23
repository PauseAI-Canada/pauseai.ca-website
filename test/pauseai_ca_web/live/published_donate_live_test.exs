defmodule PauseAiCaWeb.PublishedDonateLiveTest do
  use PauseAiCaWeb.ConnCase, async: false
  import Phoenix.LiveViewTest
  import PauseAiCa.AccountsFixtures
  alias PauseAiCa.Repo
  alias PauseAiCa.Accounts.Scope
  alias PauseAiCa.Donations.{Page, PageRevision, Pages, Pledge}
  alias PauseAiCaWeb.DonationPageContent

  test "public fallback reads do not create CMS records", %{conn: conn} do
    for path <- ["/en/donate", "/fr/faire-un-don"] do
      {:ok, view, _} = live(conn, path)
      assert has_element?(view, "#donation-email", "pauseaicanada@proton.me")
      refute has_element?(view, "#donation-gift-form")
    end

    assert Repo.aggregate(Page, :count) == 0
    assert Repo.aggregate(PageRevision, :count) == 0
  end

  test "only the published bilingual snapshot reaches the public page", %{conn: conn} do
    scope = admin_scope()
    {:ok, page} = Pages.get_or_create(scope)
    payload = payload()
    {:ok, draft} = Pages.save(scope, page, payload)
    {:ok, before, _} = live(conn, "/en/donate")
    refute has_element?(before, "h1", "Published English title")
    {:ok, published} = Pages.publish(scope, draft)

    for {path, title} <- [
          {"/en/donate", "Published English title"},
          {"/fr/faire-un-don", "Titre français publié"}
        ] do
      {:ok, view, _} = live(conn, path)
      assert has_element?(view, "h1", title)
      assert has_element?(view, "#donation-funding-unknown")
      assert has_element?(view, "#donation-plan-volunteer:checked")

      assert has_element?(
               view,
               "#donation-budget-volunteer",
               if(path == "/en/donate", do: "Local groups", else: "groupes locaux")
             )

      refute has_element?(view, "#donation-minimum-progress")
      refute has_element?(view, "#donation-funding-source")
      refute has_element?(view, "#donation-funding-raised")
      refute has_element?(view, "#donation-gift-form")
      refute has_element?(view, "#donation-buckets")
      assert Repo.aggregate(Pledge, :count) == 0
      assert has_element?(view, "#manifund-donate[data-donation='manifund'][target='_blank']")
      assert has_element?(view, "#donation-brochure[data-donation='brochure']")

      expected_phrase =
        if path == "/fr/faire-un-don",
          do: "Un compte Manifund est nécessaire pour faire un don",
          else: "A Manifund account is required to donate"

      assert has_element?(
               view,
               "#manifund-account-requirement mark.bg-yellow-200",
               expected_phrase
             )

      assert has_element?(view, "#donation-email", "pauseaicanada@proton.me")
    end

    later = put_in(payload, ["editions", "en", "title"], "Secret unfinished draft")
    assert {:ok, _} = Pages.save(scope, published, later)
    {:ok, view, _} = live(conn, "/en/donate")
    assert has_element?(view, "h1", "Published English title")
    refute render(view) =~ "Secret unfinished draft"
  end

  test "Interac starts closed during the active campaign and open afterwards", %{conn: conn} do
    previous = Application.get_env(:pauseai_ca, :manifund_donations_enabled)
    on_exit(fn -> Application.put_env(:pauseai_ca, :manifund_donations_enabled, previous) end)
    publish(payload())

    for active <- [true, false] do
      Application.put_env(:pauseai_ca, :manifund_donations_enabled, active)
      {:ok, view, _} = live(conn, "/fr/faire-un-don")
      assert has_element?(view, "details#donate-interac > summary")
      assert has_element?(view, "details#donate-interac[open]") == not active
    end
  end

  test "each annual plan uses its own seven line items and a rounded annual total" do
    html = render_component(&DonationPageContent.content/1, page: payload(), locale: "en")
    doc = LazyHTML.from_fragment(html)

    for {key, amount, tab, costs} <- [
          {"volunteer", "US$99,957", 383_622_904,
           [1_780_000, 1_150_000, 3_469_680, 1_950_000, 0, 1_170_000, 475_984]},
          {"part-time", "US$269,119", 978_667_115,
           [1_930_000, 1_190_000, 3_555_000, 2_060_000, 15_155_400, 1_740_000, 1_281_520]},
          {"full", "US$522,666", 1001,
           [3_840_000, 2_380_000, 7_110_000, 460_000, 34_247_680, 1_740_000, 2_488_884]}
        ] do
      panel = LazyHTML.query(doc, "#donation-budget-#{key}")

      assert LazyHTML.query(panel, "[data-cost]")
             |> LazyHTML.attribute("data-cost")
             |> Enum.map(&String.to_integer/1) == costs

      assert LazyHTML.query(panel, "a")
             |> LazyHTML.attribute("href")
             |> hd()
             |> String.ends_with?("#gid=#{tab}")

      assert LazyHTML.query(doc, "label[for='donation-plan-#{key}'] b") |> LazyHTML.text() ==
               amount
    end

    refute html =~ "Remaining authored heading"
    refute html =~ "Try a donation"
  end

  test "plan controls identify their panels in both editions with no duplicate ids or gift submission" do
    for locale <- ["en", "fr"] do
      html = render_component(&DonationPageContent.content/1, page: payload(), locale: locale)
      doc = LazyHTML.from_fragment(html)
      ids = doc |> LazyHTML.query("[id]") |> LazyHTML.attribute("id")
      assert Enum.uniq(ids) == ids

      assert LazyHTML.query(doc, "#donation-plans input:checked") |> LazyHTML.attribute("value") ==
               ["volunteer"]

      for id <-
            LazyHTML.query(doc, "#donation-plans [aria-controls]")
            |> LazyHTML.attribute("aria-controls"),
          do: assert(id in ids)

      assert LazyHTML.query(
               doc,
               "#donation-plans [phx-change], #donation-plans [phx-click], #donation-mobile-dialog"
             )
             |> Enum.empty?()
    end
  end

  test "CMS preview has its own control ids and no live payment, budget or tracking links" do
    html =
      render_component(&DonationPageContent.content/1,
        page: payload(),
        locale: "fr",
        preview_mode: true
      )

    doc = LazyHTML.from_fragment(html)

    assert LazyHTML.query(doc, "#donation-cms-preview-plans input[type=radio]") |> Enum.count() ==
             3

    assert LazyHTML.query(doc, "a[href], [data-donation], [phx-hook*='TrackOutbound']")
           |> Enum.empty?()

    assert html =~ "Équipe complète"
    assert html =~ "522 666 $ US"
  end

  test "retired gift events never change a pledge, revision or plan", %{conn: conn} do
    publish(payload())
    revisions = Repo.aggregate(PageRevision, :count)
    {:ok, view, _} = live(conn, "/en/donate")
    render_change(view, "preview_gift", %{"gift" => %{"amount" => "50"}})
    render_click(view, "save", %{"pledge" => %{"amount" => "50"}})
    assert Repo.aggregate(Pledge, :count) == 0
    assert Repo.aggregate(PageRevision, :count) == revisions
    assert has_element?(view, "#donation-plan-volunteer:checked")
  end

  test "public funding uses only the configured campaign and discloses the dated pending-offer measure",
       %{conn: conn} do
    enable_funding(15_001)
    published = publish(payload())
    {:ok, view, html} = live(conn, "/en/donate")
    assert has_element?(view, "#donation-funding-source", "Pending Manifund offers")
    assert html =~ "These offers have not been received"
    assert html =~ "1.4038"
    assert has_element?(view, "#donation-plans")
    refute html =~ "Remaining authored heading"

    changed =
      put_in(payload(), ["links", "campaign"], "https://manifund.org/projects/another-project")

    scope = admin_scope()
    {:ok, draft} = Pages.save(scope, published, changed)
    {:ok, _} = Pages.publish(scope, draft)
    {:ok, mismatched, _} = live(conn, "/en/donate")
    refute has_element?(mismatched, "#donation-funding-source")
    refute has_element?(mismatched, "#donation-minimum-progress")
    assert has_element?(mismatched, "#donation-funding-unknown")
    assert has_element?(mismatched, "#donation-plans")
    assert has_element?(mismatched, "#manifund-donate")
  end

  test "the campaign percentage uses its USD minimum and stays independent of the annual plans",
       %{conn: conn} do
    enable_funding(14_113)
    publish(payload())

    for {path, percent, minimum} <- [
          {"/en/donate", "1.0% of the minimum", "US$9,900"},
          {"/fr/faire-un-don", "1,0 % du minimum", "9 900 $ US"}
        ] do
      {:ok, view, _} = live(conn, path)
      assert has_element?(view, "#donation-allocation-header #donation-minimum-percent", percent)
      refute has_element?(view, "#menu-countdown")
      assert has_element?(view, "#donation-minimum-amount", minimum)

      assert has_element?(
               view,
               "#donation-minimum-progress [role=progressbar][aria-valuenow='1.0']"
             )

      assert has_element?(view, "#donation-budget-full")
      assert has_element?(view, "#donation-minimum-percent", percent)
      {:ok, reloaded, _} = live(conn, path)
      assert has_element?(reloaded, "#donation-minimum-percent", percent)
    end
  end

  test "active funding uses the campaign goal independently of the annual plans", %{conn: conn} do
    enable_funding(1_443_391, %{measure: :raised, raised_minor: 1_010_000})
    publish(put_in(Pages.defaults(), ["editions", "en", "title"], "Active campaign"))

    for path <- ["/en/donate", "/fr/faire-un-don"] do
      {:ok, view, _} = live(conn, path)

      {raised, goal} =
        if path == "/en/donate",
          do: {"US$10,100", "US$100,000"},
          else: {"10 100 $ US", "100 000 $ US"}

      assert has_element?(view, "#donation-funding-raised", raised)
      assert has_element?(view, "#donation-funding-raised", goal)

      assert has_element?(
               view,
               "#donation-funding-raised progress[value='1010000'][max='10000000']"
             )

      refute has_element?(view, "#donation-goals")
      assert has_element?(view, "a#donation-outlook[href='/documents/paic-outlook-2027.pdf']")
      pdf = get(conn, "/documents/paic-outlook-2027.pdf")
      assert response(pdf, 200) =~ "%PDF-"
      assert get_resp_header(pdf, "content-type") |> List.first() =~ "application/pdf"
      assert has_element?(view, "#donation-budget-volunteer [data-cost='1780000']")
      refute has_element?(view, "#donation-funding-unknown")
      refute has_element?(view, "#donation-funding-source")
      refute has_element?(view, "#donation-minimum-progress")
    end
  end

  defp enable_funding(amount, overrides \\ %{}) do
    keys = [:donation_funding_enabled, :manifund_donations_enabled, :donation_funding_cache]
    previous = Map.new(keys, &{&1, Application.fetch_env(:pauseai_ca, &1)})

    on_exit(fn ->
      for {key, value} <- previous do
        case value do
          {:ok, value} -> Application.put_env(:pauseai_ca, key, value)
          :error -> Application.delete_env(:pauseai_ca, key)
        end
      end
    end)

    {:ok, campaign} = PauseAiCa.Donations.Campaign.current()
    now = DateTime.utc_now()

    value =
      %{
        project_id: campaign.project_id,
        amount_minor: amount,
        source_currency: "USD",
        pending_offer_minor: 10_000,
        currency: "CAD",
        measure: :pending_offers,
        received_minor: nil,
        fx_rate: "1.4038",
        fx_date: DateTime.to_date(now),
        fetched_at: now
      }
      |> Map.merge(overrides)

    parent = self()

    cache =
      start_supervised!(
        {PhoenixDonations.Cache,
         fetcher: fn ->
           send(parent, {:fetch_started, self()})

           receive do
             :release -> {:ok, value}
           end
         end,
         refresh_interval_ms: :infinity,
         max_age_seconds: 900}
      )

    assert_receive {:fetch_started, worker}
    ref = Process.monitor(worker)
    send(worker, :release)
    assert_receive {:DOWN, ^ref, :process, ^worker, :normal}
    assert {:ok, _} = PauseAiCa.Donations.Funding.observation(cache, now)
    Application.put_env(:pauseai_ca, :donation_funding_enabled, true)
    Application.put_env(:pauseai_ca, :manifund_donations_enabled, true)
    Application.put_env(:pauseai_ca, :donation_funding_cache, cache)
  end

  test "account emphasis preserves authored copy, escapes markup and leaves different wording unchanged" do
    note =
      "Custom preface. A Manifund account is required to donate. Authored qualification <em>stays text</em>."

    html = render_component(&DonationPageContent.account_requirement/1, text: note, locale: "en")
    document = LazyHTML.from_fragment(html)

    assert LazyHTML.query(document, "mark") |> LazyHTML.text() ==
             "A Manifund account is required to donate"

    assert LazyHTML.query(document, "em") |> Enum.empty?()
    assert LazyHTML.text(document) |> String.trim() == note
    changed = "Use the account described in this authored note."

    html =
      render_component(&DonationPageContent.account_requirement/1, text: changed, locale: "en")

    assert LazyHTML.from_fragment(html) |> LazyHTML.query("mark") |> Enum.empty?()
    assert html =~ changed
  end

  defp admin_scope do
    user_fixture()
    |> Ecto.Changeset.change(superadmin: true)
    |> Repo.update!()
    |> Scope.for_user()
  end

  defp publish(payload) do
    scope = admin_scope()
    {:ok, page} = Pages.get_or_create(scope)
    {:ok, draft} = Pages.save(scope, page, payload)
    {:ok, published} = Pages.publish(scope, draft)
    published
  end

  defp payload do
    Pages.defaults()
    |> put_in(["editions", "en", "title"], "Published English title")
    |> put_in(["editions", "fr", "title"], "Titre français publié")
    |> put_in(["editions", "en", "remaining_heading"], "Remaining authored heading")
    |> Map.put("stages", [
      %{
        "id" => "first",
        "label_en" => "First complete budget",
        "label_fr" => "Premier budget complet",
        "target_minor" => 30_000,
        "buckets" => [
          bucket("large", 20_000),
          bucket("small-first", 5_000),
          bucket("small-second", 5_000)
        ]
      },
      %{
        "id" => "second",
        "label_en" => "Second complete budget",
        "label_fr" => "Deuxième budget complet",
        "target_minor" => 50_000,
        "buckets" => [bucket("next", 50_000)]
      }
    ])
  end

  defp bucket(id, amount),
    do: %{"id" => id, "label_en" => id, "label_fr" => id, "amount_minor" => amount}
end
