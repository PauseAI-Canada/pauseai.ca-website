defmodule PauseAiCaWeb.AuthLayout do
  @moduledoc """
  Shared account-page layout. Branding follows the active Gettext locale.
  Callers may provide matching localized headings or separate bilingual headings.
  """

  use Phoenix.Component
  use Gettext, backend: PauseAiCaWeb.Gettext

  attr :title_en, :string, required: true
  attr :title_fr, :string, required: true
  slot :subtitle
  slot :inner_block, required: true

  def panel(assigns) do
    ~H"""
    <div class="pa-auth">
      <div class="pa-auth-form">
        <div>
          <h1 class="font-heading">{@title_en}</h1>
          <p :if={@title_fr != @title_en} class="pa-lead mt-2" lang="fr">{@title_fr}</p>
          <div :if={@subtitle != []} class="mt-5 leading-7">{render_slot(@subtitle)}</div>
          <div class="mt-7">{render_slot(@inner_block)}</div>
        </div>
      </div>
      <figure class="pa-auth-photo">
        <PauseAiCaWeb.Street.street_photo
          name="toronto-treaty-now"
          sizes="(min-width: 900px) 52vw, 1px"
        />
        <figcaption class="pa-credit">
          <PauseAiCaWeb.Street.photo_credit name="toronto-treaty-now" />
        </figcaption>
      </figure>
    </div>
    """
  end

  @doc """
  A short line of English with its French counterpart beneath.
  """
  attr :en, :string, required: true
  attr :fr, :string, required: true

  def bilingual(assigns) do
    ~H"""
    <p class="leading-7 text-stone-600">{@en}</p>
    <p class="mt-1 leading-7 text-stone-500">{@fr}</p>
    """
  end
end
