# PauseAI Canada website

The English and French website for PauseAI Canada / PauseIA Canada: information
about AI risks, ways to take action, and tools for volunteers and organizers.

**English:** <https://pauseai.ca> · **Français:** <https://pauseia.ca>

Both domains serve the same application.

## What people can do

- Answer three questions and explore suggested readings about AI risks, a pause
  in development, and international coordination.
- Read campaign updates, protest reports, press releases, and the movement's
  strategy.
- Create an account to save resources, keep track of actions, and find their
  member of Parliament.
- Prepare a message to their MP through the Warning Shot campaign.
- Subscribe to updates or pledge a one-time or monthly contribution. Pledges
  record an intention to give; the site does not collect payments yet.

## Organizing and administration

Authorized organizers can create accounts individually or in batches by pasting
spreadsheet rows or uploading CSV files. They can assign a group for the batch,
override it for an individual row, save drafts, review the recipients, and send
invitations. Account management includes group assignments and recorded email
history, with access limited by role and group.

Superadmins can review donation pledges and site activity. Browser-visit totals
use Toronto calendar days; signed-in superadmins and explicitly excluded
browsers do not count. These are browser-visit measurements, not a count of people.

## HTTP security baseline

Plug 1.20.4 or later in the 1.20 series is required so empty multipart headers
count toward the request size limit. The multipart budget regression covers
rejection of excessive framing and acceptance of an ordinary small form.

After a successful staging deployment, CI publishes a
`staging-restoration-receipt` artifact with the current release/source identity,
retained release artifact digest and expiry, and public health result. Restoration
still requires a fresh data/schema/upload preservation baseline, a current owner
window, and exact rollback/reapply checks. The receipt grants no deployment or
data-restore authority.

The website pins Bandit 1.14.1 with its required HPAX 1.1.0 and Thousand Island
1.6.0 dependencies, retaining Decimal 3.1.2 and plug_crypto 2.2.1. Feature releases
carry this tested security baseline through the normal CI and staging checks.

## Stack

- Elixir 1.20.2 / Erlang OTP 29
- Phoenix 1.8 and Phoenix LiveView 1.2
- PostgreSQL 18
- Tailwind CSS 4 through Phoenix's Tailwind integration

Exact package versions are recorded in [`mix.lock`](mix.lock).

## Local development

Install Elixir, Erlang, and PostgreSQL, then:

```bash
mix setup
mix phx.server
```

Open <http://localhost:4013>. The French-domain entry point is
<http://pauseia.localhost:4013>. Development email is captured locally at
<http://localhost:4013/dev/mailbox>.

The development server listens on all interfaces, so you can also open
`http://<your-machine>:4013` from a phone or tablet on the same network. Set
`PORT` to use a different port.

Before proposing a change:

```bash
mix precommit
```

Browser acceptance tests additionally need Node.js 22 and Playwright's Chromium
browser. Run the suite with:

```bash
mix test.atdd
```

Use a separate `MIX_TEST_PARTITION` and `ATDD_PORT` when running concurrent
checkouts. Development and test mail must remain isolated from live delivery.

## Acceptance-test harness

The shared [AcceptanceHarness repository on GitHub](https://github.com/ogourment/acceptance_harness)
is a public code mirror containing the harness implementation and documentation.
The website pins its dependency in `mix.exs` and `mix.lock`. Acceptance evidence
records completed journeys and visible coverage gaps; an unfinished journey is
not reported as passed.

## Privacy

Questionnaire answers are kept in browser storage and associated with a random
first-party browser identifier for learning metrics. Learning visits, resource
opens, and bookmarks use that identifier. Signing in associates those signals
with the account to reduce double-counting. Account action records are private
to their owner. Browser-visit counts store daily aggregates without retaining
IP addresses or user agents.

See the [privacy policy](https://pauseai.ca/en/privacy) for data handling,
service providers, and choices. The website application and its database are
hosted in Canada.

## Design system

Colours, type, layout and components are described in
[`docs/design-system.md`](docs/design-system.md).

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md) for development and editorial guidance.
Contributions can include clearer wording, translations, source corrections,
accessibility improvements, and code.

## Newsletter provider synchronization · 0.7.3

Concurrent history reconciliation passes share a PostgreSQL advisory lock. A pass
that finds the lock already held skips quietly; it does not fetch provider history
or change the saved synchronization result. Provider failures and unexpected
reconciliation exceptions remain errors. This avoids false operations failure and
recovery alerts when another pass succeeds at the same time.

## Donation services

The donation page offers Zeffy and, once configured, PauseAI Canada's own Stripe account.
Stripe is used only through public Payment Links, so the site holds no secret key and never
sees card data. Set the links at release time; the Stripe choice stays hidden until they exist:

- `PAUSEAI_STRIPE_ONCE_URL`: a one-time link where the donor chooses the amount, in CAD
- `PAUSEAI_STRIPE_MONTHLY_5_URL`, `_10_`, `_25_`, `_50_`, `_100_` and `_250_`: monthly links in CAD

PauseAI Canada's links were created on December 24, 2026 and are switched off in Stripe. They stay
off until PauseAI Canada decides to open card donations there. No real checkout has been tested.

| Setting | Link |
| --- | --- |
| `PAUSEAI_STRIPE_ONCE_URL` | https://donate.stripe.com/14A14m7mN20Vcrw4nJdZ600 |
| `PAUSEAI_STRIPE_MONTHLY_5_URL` | https://donate.stripe.com/fZu14m4aBgVP2QWcUfdZ601 |
| `PAUSEAI_STRIPE_MONTHLY_10_URL` | https://donate.stripe.com/9B6eVc7mN20VezE5rNdZ602 |
| `PAUSEAI_STRIPE_MONTHLY_25_URL` | https://donate.stripe.com/aFacN48qReNHezE4nJdZ603 |
| `PAUSEAI_STRIPE_MONTHLY_50_URL` | https://donate.stripe.com/5kQ3cuePffRL0IO7zVdZ604 |
| `PAUSEAI_STRIPE_MONTHLY_100_URL` | https://donate.stripe.com/cNieVcePfaxr77c7zVdZ605 |
| `PAUSEAI_STRIPE_MONTHLY_250_URL` | https://donate.stripe.com/14A3cu7mNfRLdvA3jFdZ606 |

Set `config :pauseai_ca, :zeffy_form_on_page, true` to show Zeffy's form on the page instead of a button.

`/en/donate?gift=monthly-25` and `/fr/faire-un-don?gift=once` redirect straight to a configured link.
The form asking donors to describe an Interac transfer is off unless
`config :pauseai_ca, :interac_declaration_enabled, true` is set.
