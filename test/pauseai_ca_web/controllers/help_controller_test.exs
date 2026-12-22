defmodule PauseAiCaWeb.HelpControllerTest do
  use PauseAiCaWeb.ConnCase, async: true

  test "visitors can reach Help, change language and download every guide" do
    for {locale, path, other} <- [{"en", "/en/help", "/fr/aide"}, {"fr", "/fr/aide", "/en/help"}] do
      home = get(build_conn(), "/" <> locale) |> html_response(200)
      assert home =~ ~s(href="#{path}")

      for slug <- ~w(volunteer ottawa montreal) do
        page = get(build_conn(), path <> "?guide=" <> slug) |> html_response(200)
        assert page =~ ~s(href="#{other}?guide=#{slug}")
        name = if slug == "volunteer", do: "volunteer-" <> locale, else: slug

        for ext <- ~w(mp4 vtt webp) do
          file = "/documents/help/" <> name <> "." <> ext
          assert page =~ file
          assert File.regular?(Application.app_dir(:pauseai_ca, "priv/static" <> file))
        end
      end

      fallback = get(build_conn(), path <> "?guide=unknown") |> html_response(200)
      assert fallback =~ "volunteer-#{locale}.mp4"
    end
  end
end
