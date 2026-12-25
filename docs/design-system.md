# Design system

Everything is in `assets/css/street.css`, loaded after Tailwind and `app.css`. Use its tokens and
classes before writing new CSS. Later sections of the file override earlier ones.

## Colour

| Token | Value | Use |
| --- | --- | --- |
| `--color-brand` | `#ff9416` | One large colour field per view, main button, small marks |
| `--color-brand-wash` | `#ffe7cc` | Soft panels, the open question, hover |
| `--color-brand-ink` | `#8f4700` | Text links on white or wash. Plain orange text is too pale to read. |
| `--ink`, `--paper` | `#000`, `#fff` | Text, page, second button |
| `--field` | `#f3f3f3` | Form fields, quiet buttons, unselected tabs |

No green anywhere, including charts, success messages and meters. No gradients.

## Type

| Role | Face | Size |
| --- | --- | --- |
| Page title (h1) | Roboto Slab 300 | `clamp(2.5rem, 1.5rem + 3.9vw, 4.9rem)`, line height 1.04, tracking -0.032em |
| Section title (h2) | Roboto Slab 300 | `clamp(1.8rem, 1.35rem + 1.75vw, 2.9rem)`, line height 1.12, tracking -0.022em |
| Small title (h3) | Roboto Slab 500 | 1.25rem |
| Lead text | Roboto Slab 300 | `clamp(1.15rem, 1.05rem + .5vw, 1.45rem)`, line height 1.5 |
| Body and controls | Inter 400 / 550 | 1rem; notes .9375rem; captions .75 to .8125rem |
| Organizer page title | Roboto Slab 300 | `clamp(1.9rem, 1.6rem + 1vw, 2.6rem)` |
| Name beside the logo | Saira Condensed 700 | 1.6rem. Nowhere else. |

All faces are served by the site. Do not add a font service.

## Layout

- Content width `--measure: 80rem`; side space `--edge`; use `.pa-wrap` for a row and `.pa-band` for
  vertical space (3.75 to 7.5rem).
- Corners: `--soft: 1.25rem` for photographs, panels and fields; `99px` for buttons and tabs.
- Layout changes at 640, 900 and 1200px. The full menu appears from 1200px, because French is longer.
- Space, scale and flat colour do the separating. No outlines, rules, boxed cards or drop shadows,
  except under things that float: menus, dialogs, the assistant, document covers.

## Components

| Need | Use |
| --- | --- |
| Page opening | `<Street.masthead title lead photo>`: orange field, one photograph |
| Main / second / quiet button | `.pa-btn` with `.pa-btn-orange` / `.pa-btn-ink` / `.pa-btn-line` |
| Two buttons together | `.pa-btn-pair` keeps them the same width |
| Link that stands alone | `.pa-go`: brand ink, weight 600, small chevron, no underline |
| Link inside a sentence | `.pa-link`, underlined so that colour is not the only cue |
| Related pages | `.pa-tabs`; the current page is a black pill (`aria-current`) |
| One-of-two choice | `.pa-switch` |
| Questions and answers | `.pa-faq` with `<details name="…">`: open rows, wash behind the open answer |
| Document with a cover | `.pa-docs`, `.pa-doc-inline` |
| People | `.pa-faces` for an overview, `.pa-team` with `.pa-person-name` for profiles |
| Dialog | `popover` element with `.pa-dialog` and `<Street.dialog_close>` |
| Photograph | `<Street.street_photo name>`. Credits go in `<Street.credits_dialog>`, never on the image. |

```heex
<section class="pa-wrap pa-band">
  <h2 class="font-heading">{gettext("Section title")}</h2>
  <p class="pa-lead">{gettext("One or two sentences.")}</p>
  <a class="pa-btn pa-btn-orange" href={~p"/en/donate"}>{gettext("Donate")}</a>
  <a class="pa-go" href={~p"/en/our-actions"}>{gettext("See our actions and photos")}</a>
</section>
```

## Writing and access

- Short, plain sentences. Buttons say what happens. No small label above each heading.
- Write the French for Quebec readers and have a person review it, as `CONTRIBUTING.md` asks.
- Tap targets of at least 44px, a visible focus ring, reduced motion respected, no sideways scroll at 390px.

## The assistant

Closed, the assistant is a 48px white circle in the bottom right corner. Open, it is a white panel with no outlines:
questions sit on the pale orange and answers are plain text. The "Assistant" section of `street.css` sets only how the
packaged component looks. Its markup, dragging, keyboard control and saved drafts are unchanged, and access rules stay in
`PauseAiCa.Assistant`.

## Keep when restyling

- `id`, `phx-*` and `data-*` attributes, form field names and hook names. Tests, analytics and JavaScript look them up.
- `<details>` menus, which open without JavaScript.
- `gettext/1` around every visible string.
- `preview_mode` on donation components. The CMS preview must contain no live link.
