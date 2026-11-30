defmodule PauseAiCa.Accounts.UserNotifier do
  @moduledoc """
  Transactional email for sign-in and account changes.

  Sent from the authenticated pauseai.ca domain and laid out in the PauseAI
  Canada look. Sign-in and confirmation messages follow the language of the
  requested website link; unknown-language messages offer both editions.
  """

  import Swoosh.Email

  alias PauseAiCa.Accounts.User
  alias PauseAiCa.Mailer
  alias PauseAiCaWeb.Emails.Layout

  @default_sender {"PauseAI Canada", "info@pauseai.ca"}

  defp deliver(recipient, subject, {html, text}, opts) do
    email =
      new()
      |> to(recipient)
      |> from(sender())
      |> subject(subject)
      |> html_body(html)
      |> text_body(text)

    result =
      case Keyword.fetch(opts, :sign_in_user_id) do
        {:ok, id} ->
          Mailer.deliver_sign_in(email, id)

        :error ->
          if opts[:account_access],
            do: Mailer.deliver_account_access(email, []),
            else: Mailer.deliver(email, opts)
      end

    with {:ok, _metadata} <- result do
      {:ok, email}
    end
  end

  def deliver_volunteer_invitation(user, url, opts \\ []),
    do: user |> volunteer_invitation(url) |> Mailer.deliver_account_access(opts)

  def volunteer_invitation(user, url) do
    {html, text} =
      Layout.account(
        "Welcome to PauseAI Canada",
        "Bienvenue à PauseAI Canada",
        [
          {"Thank you for offering to help PauseAI Canada. An organizer created or linked your account from a volunteer signup sheet. Sign in to confirm your email and review your profile.",
           "Merci d’avoir proposé votre aide à PauseAI Canada. Une personne de l’équipe a créé ou associé votre compte à partir d’une feuille d’inscription bénévole. Connectez-vous pour confirmer votre adresse courriel et consulter votre profil."},
          {"If this was unexpected, contact info@pauseai.ca. Your account does not subscribe you to a mailing list or enroll you in a group.",
           "Si vous ne vous y attendiez pas, contactez info@pauseai.ca. Votre compte ne vous inscrit à aucune liste de diffusion ni à aucun groupe."}
        ],
        {"Sign in", "Se connecter", url},
        footer:
          {"You received this invitation because an organizer entered your volunteer signup.",
           "Vous recevez cette invitation parce qu’une personne de l’équipe a saisi votre inscription bénévole."}
      )

    new()
    |> to(user.email)
    |> from(sender())
    |> subject("Welcome to PauseAI Canada · Bienvenue à PauseAI Canada")
    |> html_body(html)
    |> text_body(text)
  end

  def deliver_participation_invitation(user, url, opts) do
    {html, text} =
      Layout.account(
        "Your PauseAI Canada account invitation",
        "Votre invitation à créer un compte PauseIA Canada",
        [
          {"A local organizer invited you to activate a website account after meeting with you. Use the link to confirm your email and sign in.",
           "Une personne responsable de votre groupe local vous invite à activer un compte après votre rencontre. Utilisez le lien pour confirmer votre adresse courriel et vous connecter."},
          {"You can ignore this email. This invitation leaves your group membership and newsletter choices as they are.",
           "Vous pouvez ignorer ce courriel. Cette invitation ne change ni votre adhésion au groupe ni vos choix d’infolettres."}
        ],
        {"Activate account", "Activer mon compte", url},
        footer:
          {"You received this invitation after requesting local follow-up.",
           "Vous recevez cette invitation à la suite de votre demande de suivi local."}
      )

    new()
    |> to(user.email)
    |> from(sender())
    |> subject("Your account invitation · Votre invitation à créer un compte")
    |> html_body(html)
    |> text_body(text)
    |> Mailer.deliver_account_access(opts)
  end

  defp sender do
    Application.get_env(:pauseai_ca, :campaign_sender, @default_sender)
  end

  @doc """
  Deliver instructions to update a user email.
  """
  def deliver_update_email_instructions(user, url) do
    deliver(
      user.email,
      "Confirm your new address · Confirmez votre nouvelle adresse",
      Layout.account(
        "Confirm your new address",
        "Confirmez votre nouvelle adresse",
        [
          {"You asked to change the email address on your PauseAI Canada account to #{user.email}. Use the button below to confirm it.",
           "Vous avez demandé de remplacer l'adresse courriel de votre compte PauseAI Canada par #{user.email}. Utilisez le bouton ci-dessous pour la confirmer."},
          {"If you did not ask for this, ignore this message and nothing will change.",
           "Si vous n'êtes pas à l'origine de cette demande, ignorez ce message: rien ne changera."}
        ],
        {"Confirm address", "Confirmer l'adresse", url}
      ),
      account_access: true
    )
  end

  @doc """
  Notify a confirmed account that it has been granted superadmin access.
  """
  def deliver_superadmin_granted(user, url, admin_actor_id) do
    deliver(
      user.email,
      "You are now a PauseAI Canada superadmin · Vous êtes maintenant superadmin de PauseAI Canada",
      Layout.render(
        "You are now a PauseAI Canada superadmin",
        "Vous êtes maintenant superadmin de PauseAI Canada",
        [
          {"A PauseAI Canada superadmin granted your account superadmin access. You can now view movement metrics and manage superadmin access.",
           "Un·e superadmin de PauseAI Canada a accordé à votre compte l'accès superadmin. Vous pouvez maintenant consulter les indicateurs du mouvement et gérer les accès superadmin."},
          {"If you did not expect this, contact us at info@pauseai.ca.",
           "Si vous ne vous y attendiez pas, contactez-nous à info@pauseai.ca."}
        ],
        {"Open movement metrics", "Ouvrir les indicateurs du mouvement", url}
      ),
      admin_actor_id: admin_actor_id
    )
  end

  @doc """
  Deliver instructions to log in with a magic link.
  """
  def deliver_login_instructions(user, url) do
    locale = URI.decode_query(URI.parse(url).query || "")["locale"]
    locale = if locale in ["en", "fr"], do: locale

    case user do
      %User{confirmed_at: nil} -> deliver_confirmation_instructions(user, url, locale)
      _ -> deliver_magic_link_instructions(user, url, locale)
    end
  end

  defp deliver_magic_link_instructions(user, url, locale) do
    deliver(
      user.email,
      localized_subject({"Your sign-in link", "Votre lien de connexion"}, locale),
      Layout.account(
        "Your sign-in link",
        "Votre lien de connexion",
        [
          {"Use the button below to sign in to PauseAI Canada. The link works once and expires shortly.",
           "Utilisez le bouton ci-dessous pour vous connecter à PauseAI Canada. Le lien fonctionne une seule fois et expire rapidement."},
          {"If you did not ask to sign in, you can ignore this message.",
           "Si vous n'avez pas demandé à vous connecter, ignorez ce message."}
        ],
        {"Sign in", "Se connecter", url},
        locale: locale,
        language_actions: true
      ),
      sign_in_user_id: user.id
    )
  end

  defp deliver_confirmation_instructions(user, url, locale) do
    deliver(
      user.email,
      localized_subject({"Confirm your account", "Confirmez votre compte"}, locale),
      Layout.account(
        "Confirm your account",
        "Confirmez votre compte",
        [
          {"Welcome. Confirm this address to finish setting up your PauseAI Canada account.",
           "Bienvenue. Confirmez cette adresse pour terminer la création de votre compte PauseAI Canada."},
          {"Confirming proves the address is yours. We use it to sign you in, and never sell or share it.",
           "La confirmation prouve que l'adresse est bien la vôtre. Elle sert à vous connecter et n'est jamais vendue ni partagée."},
          {"If you did not create an account, you can ignore this message.",
           "Si vous n'avez pas créé de compte, ignorez ce message."}
        ],
        {"Confirm account", "Confirmer le compte", url},
        locale: locale,
        language_actions: true
      ),
      account_access: true
    )
  end

  defp localized_subject({en, _}, "en"), do: en
  defp localized_subject({_, fr}, "fr"), do: fr
  defp localized_subject({en, fr}, _), do: en <> " · " <> fr
end
