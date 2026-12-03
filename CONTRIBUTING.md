# Contributing

Thank you for helping make difficult AI-risk questions understandable in
English and French.

## Update the website

If you have editing access and the page has a CMS field for the change, use
the editor. For example, when updating a Toronto meetup, check the date,
local time and public event link. Follow the page's editorial review process.

To suggest a correction through a pull request, include the page URL, language,
proposed wording and any relevant source. Keep attendee details private.

For a code or documentation change, fork the
[PauseAI Canada website](https://github.com/PauseAI-Canada/pauseai.ca-website).
When opening the pull request, explicitly select **PauseAI-Canada/pauseai.ca-website**
as the base repository and **main** as the base branch. GitHub can otherwise
offer the parent repository. Describe what a visitor or organizer can do after
the change, how you tested it and which languages it affects. For a visual
change, show the page before and after with enough context to find the control.

Prefer an existing CMS field for editable content and an existing package for
shared behavior. Keep chapter-specific copy and links in chapter content.
If a shared component needs a change, describe the missing capability in the PR.
A maintainer can coordinate the package work and run checks requiring private
dependencies. Never post deployment credentials or real CRM records.

Follow the review conversation on the pull request.

## Development

1. Install the versions listed in `README.md`.
2. Run `mix setup`.
3. Create a focused branch.
4. Add tests for the behavior being introduced.
5. Run `mix precommit`.
6. Open a pull request explaining the visitor-facing change.

No AI assistant, agent configuration, or proprietary development tool is
required.

## Editorial changes

For a source or summary, include its canonical URL, author/publisher, original
language, and factual review date. Do not copy or translate third-party work
unless its license or explicit permission allows it.

Keep uncertainty and serious objections visible. English and French versions
both require human review.

## Personal data

Do not add new personal-data collection, trackers, public activity, or
visibility defaults without a documented privacy and security review.
