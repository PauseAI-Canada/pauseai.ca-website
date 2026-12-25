defmodule PauseAiCaWeb.EditorialCopy do
  use Gettext, backend: PauseAiCaWeb.Gettext

  @paragraphs ~w(introduction account role actions movement contact hosting contributing problem approach measures ladder_intro source_note newsletter local_participation activity profile donations external_services)

  def pages, do: [:home, :about, :strategy, :privacy]

  def page("home"), do: :home
  def page("privacy"), do: :privacy
  def page("about"), do: :about
  def page("strategy"), do: :strategy
  def page(_), do: nil

  def defaults(page, locale) do
    Gettext.with_locale(PauseAiCaWeb.Gettext, locale, fn -> Map.new(fields(page)) end)
  end

  def page_title(:home, locale) do
    Gettext.with_locale(PauseAiCaWeb.Gettext, locale, fn -> gettext("Home") end)
  end

  def page_title(page, locale), do: defaults(page, locale)["title"]

  def content_type(page, locale) do
    Gettext.with_locale(PauseAiCaWeb.Gettext, locale, fn ->
      labels = labels()

      PhoenixCMS.ContentType.new(
        page,
        Enum.map(fields(page), fn {key, text} ->
          long? = key in @paragraphs

          %{
            name: key,
            label: Map.fetch!(labels, key),
            type: if(long?, do: :text, else: :string),
            required: true,
            max_length: if(long?, do: 1200, else: 180),
            default: text
          }
        end)
      )
    end)
  end

  defp labels do
    %{
      "hosting_heading" => gettext("Hosting heading"),
      "external_services" => gettext("External services paragraph"),
      "account_heading" => gettext("Account heading"),
      "account" => gettext("Account paragraph"),
      "newsletter_heading" => gettext("Newsletter heading"),
      "newsletter" => gettext("Newsletter paragraph"),
      "local_heading" => gettext("Local participation heading"),
      "local_participation" => gettext("Local participation paragraph"),
      "activity_heading" => gettext("Activity heading"),
      "activity" => gettext("Activity paragraph"),
      "profile_heading" => gettext("Profile heading"),
      "profile" => gettext("Profile paragraph"),
      "donations_heading" => gettext("Donation pledges heading"),
      "donations" => gettext("Donation pledges paragraph"),
      "contact_line" => gettext("Contact line"),
      "starting_label" => gettext("Starting point label"),
      "starting_heading" => gettext("Starting point heading"),
      "reading_heading" => gettext("Suggested reading heading"),
      "updates_heading" => gettext("Updates heading"),
      "eyebrow" => gettext("Page label"),
      "title" => gettext("Page heading"),
      "introduction" => gettext("Introduction"),
      "role_heading" => gettext("Role heading"),
      "role" => gettext("Role paragraph"),
      "actions_heading" => gettext("Actions heading"),
      "actions" => gettext("Actions paragraph"),
      "actions_link" => gettext("Actions link label"),
      "movement_heading" => gettext("International movement heading"),
      "movement" => gettext("International movement paragraph"),
      "movement_link" => gettext("International movement link label"),
      "contact_heading" => gettext("Contact heading"),
      "contact" => gettext("Contact paragraph"),
      "join_link" => gettext("Join link label"),
      "website_heading" => gettext("Website heading"),
      "hosting" => gettext("Hosting paragraph"),
      "contributing" => gettext("Contributing paragraph"),
      "source_link" => gettext("Source link label"),
      "contribute_link" => gettext("Contribution link label"),
      "issue_link" => gettext("Issue reporting link label"),
      "privacy_link" => gettext("Privacy link label"),
      "problem_heading" => gettext("Problem heading"),
      "problem" => gettext("Problem paragraph"),
      "approach_heading" => gettext("Approach heading"),
      "approach" => gettext("Approach paragraph"),
      "measures_heading" => gettext("Measures heading"),
      "measures" => gettext("Measures paragraph"),
      "ladder_heading" => gettext("Participation heading"),
      "ladder_intro" => gettext("Participation introduction"),
      "source_note" => gettext("Source note"),
      "new_tab" => gettext("New tab accessibility label")
    }
  end

  defp fields(:about) do
    [
      {"eyebrow", gettext("PauseAI Canada")},
      {"title", gettext("Who we are")},
      {"introduction",
       gettext(
         "PauseAI Canada is a citizens’ group calling for an international pause in the development of advanced AI until its safety can be established."
       )},
      {"role_heading", gettext("Our role")},
      {"role",
       gettext(
         "We organize meetings and demonstrations, share information in French and English, and help people contact their elected representatives."
       )},
      {"actions_heading", gettext("Our recent actions")},
      {"actions",
       gettext(
         "See our September Montréal demonstration and the November 14 marches in Montréal and Toronto."
       )},
      {"actions_link", gettext("See our actions and photos")},
      {"movement_heading", gettext("Part of an international movement")},
      {"movement", gettext("We collaborate with")},
      {"movement_link", gettext("PauseAI Global")},
      {"contact_heading", gettext("Contact us")},
      {"contact", gettext("Want to participate? Join PauseAI Canada.")},
      {"join_link", gettext("Join Us")},
      {"website_heading", gettext("This website")},
      {"hosting",
       gettext(
         "The website application runs on an OVHcloud server in Beauharnois, Québec, Canada, where its application database is also hosted."
       )},
      {"contributing",
       gettext(
         "You can report a problem, suggest clearer wording, improve translations or contribute code."
       )},
      {"source_link", gettext("Source code on GitHub")},
      {"contribute_link", gettext("How to contribute")},
      {"issue_link", gettext("Report a problem or suggest a change")},
      {"privacy_link", gettext("Read our privacy policy.")}
    ]
  end

  defp fields(:strategy) do
    [
      {"title", gettext("Our strategy")},
      {"introduction",
       gettext(
         "We want Canada to support an international agreement to pause the development of the most powerful AI systems. Our work is to explain the risks, bring people together and ask elected representatives to act."
       )},
      {"problem_heading", gettext("The problem")},
      {"problem",
       gettext(
         "An agreement will need public and political support. We are building that support through conversations, local groups and contact with elected representatives."
       )},
      {"approach_heading", gettext("Our approach")},
      {"approach",
       gettext(
         "We share sources, discuss objections and help people take part: write to an MP, attend a meeting, volunteer or organize an activity."
       )},
      {"measures_heading", gettext("What we measure")},
      {"measures",
       gettext(
         "Your account lets you keep a private record of what you have done. We use combined activity counts to see which kinds of participation are growing."
       )},
      {"ladder_heading", gettext("Ways to take part")},
      {"ladder_intro",
       gettext("There is no single path. These are common ways to deepen your involvement.")},
      {"join_link", gettext("Join Us")},
      {"source_note",
       gettext(
         "This summary adapts PauseAI's movement-building analysis to the Canadian context. Read the full argument for its evidence and caveats (about 42 minutes)."
       )},
      {"source_link", gettext("Read the original article")},
      {"new_tab", gettext("Opens in a new tab")}
    ]
  end

  defp fields(:privacy) do
    [
      {"title", gettext("Privacy policy")},
      {"introduction",
       gettext(
         "This policy explains how PauseAI Canada uses information from site visits, accounts, subscriptions, recorded activities and donation pledges."
       )},
      {"hosting_heading", gettext("Hosting")},
      {"hosting",
       gettext(
         "The website application runs on an OVHcloud server in Beauharnois, Québec, Canada, where its application database is also hosted."
       )},
      {"external_services",
       gettext(
         "We also use external services for email (Brevo) and optional analytics (Google Analytics). The public source code is published on GitHub. The Canadian hosting statement applies to the website application and its database."
       )},
      {"account_heading", gettext("Your account")},
      {"account",
       gettext(
         "Your email secures your account and retrieves saved items. You can also provide a phone number and edit or remove it in your profile. We do not sell personal information."
       )},
      {"newsletter_heading", gettext("Newsletter")},
      {"newsletter",
       gettext(
         "When you subscribe, we store your email, your name if provided, your postal area, and the language of the signup page in our Canadian database. Your postal area is the first three characters of your Canadian postal code. We send a confirmation email. You can also choose an account or local follow-up in the same form. One email confirms your selected choices. Brevo delivers email; our website keeps the subscription and withdrawal records. Every newsletter includes an unsubscribe link."
       )},
      {"local_heading", gettext("Local participation")},
      {"local_participation",
       gettext(
         "When you join a local waitlist or offer help, we store your email, optional name and postal area, the location where you want to get involved, and any help details you provide. National administrators and organizers of the group you select can read your request and follow up with you. You can withdraw your request using the link in your confirmation email. Withdrawal stops local follow-up; account and newsletter choices remain separate."
       )},
      {"activity_heading", gettext("Your answers and actions")},
      {"activity",
       gettext(
         "Your answers remain in your browser for your own suggested path. We also record them with a random browser identifier so anonymous answers, Learn visits, opened resources, and bookmarks can contribute to aggregate learning metrics. We do not attach an IP address or user agent. If you sign in later, that browser's learning signals are associated with your account to avoid counting you twice. Actions saved in your account remain private."
       )},
      {"profile_heading", gettext("Your profile")},
      {"profile",
       gettext(
         "If you choose to complete your profile, we store your city, postal code, local-update preference, public information about your MP, and resources you save. You can change or remove these items in My profile."
       )},
      {"donations_heading", gettext("Donation pledges")},
      {"donations",
       gettext(
         "When you make a pledge, we store your name, email, contribution frequency, optional amount and notes, preferred language, and permission to contact you about the pledge. Authorized administrators use these details for follow-up. No payment information is collected, and making a pledge does not create an account or subscribe you to updates. Contact donate@pauseai.ca to correct or remove your pledge."
       )},
      {"contact_line", gettext("Questions: info@pauseai.ca")}
    ]
  end

  defp fields(:home) do
    [
      {"introduction",
       gettext(
         "PauseAI Canada is a citizens’ group calling for an international pause in the development of advanced AI until its safety can be established."
       )},
      {"starting_label", gettext("Your starting point")},
      {"starting_heading", gettext("Where do you stand today?")},
      {"reading_heading", gettext("Start where you have questions.")},
      {"updates_heading", gettext("Get updates or take action")}
    ]
  end
end
