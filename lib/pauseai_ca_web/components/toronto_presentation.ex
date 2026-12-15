defmodule PauseAiCaWeb.TorontoPresentation do
  @moduledoc "Host presentation and national donation destinations for the Toronto chapter."
  alias PauseAiCa.Incubators.ChapterMarkdown

  def donate_path("fr"), do: "/fr/faire-un-don"
  def donate_path(_), do: "/en/donate"

  # Only rewrite hrefs in already sanitized host-rendered Markdown. Other links,
  # image credits and chapter content remain authored by the chapter manager.
  def national_donations(html, locale) do
    Regex.replace(~r/href="([^"]+)"/, html, fn attribute, url ->
      uri = URI.parse(url)

      if url in ["/en/donate", "/fr/faire-un-don"] or
           uri.host in ["donate.stripe.com", "buy.stripe.com", "manifund.org"] or
           Regex.match?(
             ~r{\A(?:https://pauseaitoronto\.info)?/(?:donate(?:\.html)?|groups/toronto/pages/donate)(?:[?#].*)?\z},
             url
           ) do
        ~s(href="#{donate_path(locale)}")
      else
        attribute
      end
    end)
  end

  # Only the membership call to action goes to intake. An explicit chat link
  # in the body stays a chat link.
  def introduction(html, locale) do
    destination =
      PauseAiCaWeb.IncubatorsLive.directory(locale) <> "?chapter=toronto#group-participation"

    Regex.replace(
      ~r{href="https://chat\.whatsapp\.com/[^"]+">(Join us|Rejoignez-nous)</a>},
      national_donations(html, locale),
      fn _, label -> ~s(href="#{destination}">#{label}</a>) end
    )
  end

  def governance(source), do: ChapterMarkdown.toronto_profiles(source)
end
