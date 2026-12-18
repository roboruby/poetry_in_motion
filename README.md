# Poetry in Motion

A Rails app whose screens are composed while you talk. You ask an operations analyst about a
synthetic bank; the analyst answers through [RubyLLM](https://rubyllm.com) and builds the
workspace around the conversation out of [Poetry](https://poetryui.com) components: KPI rows,
tables, charts, customer cards, filter forms, buttons that ask the next question for you.

It is the reference implementation for Poetry's RubyLLM installer: what `rails g ruby_llm:chat_ui`
scaffolds, rebuilt on Poetry's chat components and grown into a generative UI workspace.

## Setup

Ruby 4.0 and Rails 8.1 (see `.ruby-version`), SQLite. No Node: JavaScript ships through importmap
and Tailwind builds through `tailwindcss-rails`. The dataset ships in the repo, so the first run
needs no download.

```sh
bin/setup                 # bundle install, database, dataset import (about 30 seconds)
cp .env.example .env      # put your OpenRouter key in it
bin/dev                   # http://localhost:3000
```

`bin/setup` runs `bin/rails banking:setup`, which extracts `db/data/bank_sqlite.db.tar.xz`
(32 MB in git, 107 MB extracted; `tar` handles the xz on macOS and on Linux with `xz` installed)
into `tmp/banking/` and copies all seven tables into the app database with the dataset's own ids:
50,000 customers, 75,000 accounts, 100,000 cards, 5,000 merchants, 500 branches, 30,000 loans,
1,000,000 transactions. Re-run with `FORCE=1` to reimport; `bin/rails banking:stats` prints the
counts. If the bundled archive is ever removed, the task falls back to Kaggle's public download.

The analyst runs on RubyLLM 2.2 and answers through [OpenRouter](https://openrouter.ai).
`OPENROUTER_API_KEY` is read from `.env` in development and test (dotenv) or from the
environment, and the one key pays for both models the app asks:

- `POETRY_IN_MOTION_MODEL` is the analyst, any OpenRouter model with tool calling. The default is
  `anthropic/claude-sonnet-5.5`.
- `POETRY_IN_MOTION_DECISION_MODEL` is the decision model that places a question on a prepared
  screen before the analyst is asked (see "The fast lane"). The default is `~typesafe/jev-latest`,
  TypeSafe's Jev; OpenRouter reports what each decision costs, and the app records it.
  `POETRY_IN_MOTION_FAST_LANE=off` sends every question to the analyst.

Without a key the app runs, shows the workspaces, and tells you in the chat panel that the
analyst cannot answer.

Poetry comes from RubyGems, 0.2.0 or newer (`poetry`, `poetry-charts` and `poetry-agent` in the
`Gemfile`); `bundle update --conservative poetry poetry-charts poetry-agent` moves the family
forward together.

## Using it

Open the app and press **New workspace**. A workspace is one conversation and the screens it
produced; the list on the home page shows every workspace with its surface count.

**The chat panel** starts center stage on the empty canvas with four suggested questions. Type a
question and press Enter (Shift+Enter breaks a line), or click a suggestion. A status line says
what is happening ("Deciding", "Thinking", "Summing up", "Retrying"). Each turn shows one trace
of the work behind it, a line a step: "Chose a prepared screen · Merchants 175 ms", "Ranked
merchants 10 rows", "Composed a surface · Top merchants by volume Ready". Then the reply streams
in as Markdown. It is deliberately short: the answer is on the canvas. Send becomes Stop while
the analyst answers; a stopped reply keeps what was written and says it was stopped. A reply
carries thumbs, and its sources when the model cited any.

**The canvas** fills with surfaces as answers arrive. Each surface is a titled tile: a dashboard
of KPIs with charts and tables, a customer profile with its accounts and recent activity, a ranked
list, a trend chart, a filter form. When the first surface lands, the chat panel docks to the
bottom right; the minimize button collapses it to a pill that counts unread lines, and the pill
opens it again. The × on a tile removes that surface without asking the analyst.

**Surfaces talk back.** A button inside a surface ("Show merchant detail", "Show all
transactions") sends its event and any bound fields to the analyst as a new turn, marked in the
chat as "You pressed …". Filter fields (text, choices, dates) carry their values along; a field
with a check (required, email, numeric) is validated in the browser and again on the server, and a
failed check re-renders the surface with the message instead of asking the analyst.

**Follow-ups evolve the canvas.** Refining a question about the same subject updates the existing
surface in place (new rows, a retitle, another chart) rather than adding a duplicate; a new subject
gets a new surface. Ask to remove something and it goes.

Good first questions: "Give me an overview of the bank", "Which merchants take the most money?",
"Show me our riskiest large loans", "How did transaction volume move through 2025?", "Find
customers in London with excellent credit", "Open the profile for CUS000MKX5RHTAP".

## How it works

**A chat is a workspace.** `Chat` and `Message` are RubyLLM's `acts_as_chat` / `acts_as_message`
records. The workspace state is not HTML: `ui_events` stores the A2UI messages the analyst emitted
(`createSurface`, `updateComponents`, `updateDataModel`, `deleteSurface`), and `Chat#surface_session`
replays them through poetry-agent's `Poetry::Agent::A2UI::Session` on every request.

**The analyst** (`app/agents/analyst.rb`) is a `RubyLLM::Agent`: the class declares the chat
model, the instructions (`app/prompts/analyst/instructions.txt.erb`, rendered each time a chat is
loaded and never stored), the tools, and prompt caching. `Analyst.find(id)` is the chat with all
of that applied. It gets two kinds of tools from `app/tools/`:

- Data tools query the dataset in SQL and answer JSON: `bank_overview`, `search_customers`,
  `customer_profile`, `transactions`, `loans`, `merchants`, `branches`, and `aggregate` (any metric
  by month, year, account type, card type, city, merchant, or credit band, narrowed to one
  merchant, customer, or account when asked).
- UI tools put Poetry on the page: `render_surface`, `update_surface`, `remove_surface`. Their
  parameters are the component vocabulary in `app/lib/workspace/vocabulary.rb`, declared once and
  reflected as the prompt text, the tool JSON schema, and the catalog the renderer understands.

**The fast lane.** A text model takes five to ten seconds to answer a question with a screen: two
or three rounds, the last of them writing the surface out token by token. Most first questions
ask for one of a few screens, so those are decided, not written:

1. `Triage` (`app/judges/triage.rb`) is a `RubyLLM::Judge` on a decision model. In one request of
   about a fifth of a second it answers typed questions about the message: what the person wants,
   which screen, over which measure, split and year, whether the rows are held to a filter, and
   how it should be laid out (which chart, a table or not, totals or not, how many rows). The
   connection to the provider is kept open between questions (`KeptOpenAdapter` in
   `config/initializers/ruby_llm.rb`), so no request waits for a new one to be opened.
2. `Workspace::Plan` reads the answers and gives a plan only when the model was sure. A question
   that is not for a prepared screen ("why did volume dip in February?", "top merchants in
   London", "make it a pie") gets none.
3. `Workspace::FastLane` asks the data tools itself and puts the screen up through
   `render_surface`. A `Workspace::Screen` (overview, breakdown, merchants, loans, in
   `app/lib/workspace/screens/`) assembles it from `Workspace::Blocks`: a row of totals, a chart in
   a card, a table in a card. The layout is part of the plan, so "top 5 merchants as a donut" and
   "which merchants take the most money" are different screens.
4. The lane writes its work into the conversation as the analyst's own rounds (the tool calls,
   their results, the surface), and the analyst then answers from that transcript in one round.
   A later turn knows what is on the workspace and where its figures came from.

Anything the lane does not take, and anything that goes wrong in it, is the analyst's as before:
the lane writes nothing until it has every answer it needs. A prepared screen is up about a third
to half a second after Send, and its turn ends in two to four seconds.

The wording of Triage's questions is the program. `bin/rails triage:eval` asks the model every
question in `test/evals/` (live, with your key) and compares the plans; the mistake it guards
against is a screen put up for a question it does not answer. Adding a screen is a subclass of
`Workspace::Screen`, an option in Triage's screen question, a name in `Plan::SCREENS`, and cases
in the evals.

**Rendering** is poetry-agent's A2UI renderer with a custom catalog (`app/lib/workspace/catalog.rb`):
the spec's basic catalog (text, layout, forms, buttons) plus `Grid`, `Stat`, `Badge`, `Table`,
`Chart` (bar, line, area, pie, donut from poetry-charts), `Metadata`, and `Empty`. Every component
renders a Poetry component; the analyst never writes HTML. `Workspace::Composer` validates a
surface by replaying the session and rendering it once, persists the accepted messages, and streams
the changed tiles over Turbo Streams. Rejected surfaces (an unknown component, a cycle) come back
to the model as errors and persist nothing. A surface's data model can point at a tool's latest
result (`{ "fromTool": "merchants", "key": "rows" }`) so the model never retypes rows it just
fetched; the composer copies the result in before validating.

**Streaming** follows Poetry's message scroller contract: rows are appended when a message is
created and morphed in place while the assistant writes, through poetry-agent's versioned
`vreplace` stream action, so a late frame never repaints a settled row. `ChatResponseJob` runs the
turn; `Workspace::Streamer` owns every broadcast and `Workspace::TextStream` the reply as it is
written. A turn's tool calls are one trace (`Workspace::Trace`), drawn on the turn's first row
and redrawn as each step lands. Stop sets a flag RubyLLM checks between chunks: the reply written
so far is kept, its Markdown closed. When the provider fails mid-stream or a tool call's JSON is
cut off before it closes (RubyLLM raises a `ToolCallParseError` that carries the finish reason),
the job retries the turn twice, telling the model to send a smaller surface when its own output
size was the cause. The model's thinking counts against the same output limit, so the analyst
has 32,000 tokens and is asked to think lightly (`app/agents/analyst.rb`): with 16,000 and the
thinking left to the model, a screen worked out row by row was cut off. One turn runs at a time: `Chat#claim_turn` takes it in a single statement.

**Two-way surfaces.** A `Button` with an agent event posts to `SurfaceActionsController`: the
bound inputs are written into the surface's data model (and the event log), the event becomes a
user turn prefixed `[ui action]`, and the analyst answers by updating the workspace.

**A Content Security Policy** (`config/initializers/content_security_policy.rb`) keeps the page on
its own origin, since the page draws what a model wrote. A script runs only with the page's nonce
and nothing is loaded from or sent to another host, so a reply or a surface that carried a script
or a remote image is refused by the browser. Inline styles stay allowed: Poetry writes a value that
belongs to one instance as a style attribute, and a chart streamed from the job carries a `<style>`
block with no request to take a nonce from.

**The dock** (`workspace_controller.js`) has three states: `hero` while the canvas is empty,
`docked` bottom-right once a surface exists, `minimized` as a pill with an unread count. The
canvas and the dock are one page; nothing is client-rendered beyond Stimulus.

## Layout

```
app/agents/analyst.rb              the analyst: model, tools, instructions, caching
app/judges/triage.rb               the decision model's questions
app/prompts/analyst/               the system prompt (ERB over the vocabulary)
app/tools/                         RubyLLM tools: data and surfaces
app/lib/workspace/                 vocabulary, catalog, composer, streamer, text stream, trace
app/lib/workspace/{fast_lane,plan,screen,blocks}.rb, screens/   the fast lane
app/lib/banking/                   dataset extraction and import
app/models/{customer,account,...}  read-only dataset models
app/models/{chat,message,ui_event} the conversation and the surface event log
app/views/blocks/_chat.html.erb    the chat panel (Poetry's chat block)
app/views/messages/                a row, its trace, its thumbs
app/views/surfaces/                tiles and A2UI surfaces
app/javascript/controllers/        workspace (dock states)
config/initializers/ruby_llm.rb    RubyLLM configuration
db/data/                           the dataset archive and its license note
test/evals/                        questions for bin/rails triage:eval
```

## Tests

```sh
bin/rails test        # models, catalog, composer, tools, controllers, whole turns, the fast lane
bin/rails test:system # the page in a browser
bin/ci                # the full check: RuboCop, bundler-audit, importmap audit, Brakeman, poetry:check, tests
bin/poetry check      # Poetry's own lint of the templates
bin/rails triage:eval # the decision model against test/evals (live: needs the key)
```

Tests run against small fixtures and never call a model: whole turns are scripted with RubyLLM's
test helper (`stub_replies`), and the decision model's answers with `judgment` in the test helper.
The dataset is only needed to use the app.

## Credits

Dataset: [Synthetic Banking Dataset](https://www.kaggle.com/datasets/akrambelha/synthetic-banking-dataset-csv-sql-sqlite)
by akrambelha, CC BY 4.0, redistributed unchanged in `db/data/`. Fully synthetic; no real people or
accounts.
