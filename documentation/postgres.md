# PostgreSQL

Everything in `ash_localize` works on every data layer. Two things need PostgreSQL
itself, and compile in only when your application declares both `ash_postgres` and
`localize_sql`:

- `collate/2`, an expression that sorts and compares text by the rules of a
  locale, and `AshLocalize.Calculations.Collated`, a calculation that does the same
  without configuration.
- `AshLocalize.Types.Duration`, a `Localize.Duration` stored in an `interval`
  column.

```elixir
{:ash_postgres, "~> 2.16"},
{:localize_sql, "~> 2.0"}
```

## Sorting by locale

A database sorts text by the collation of its column, which is rarely the reader's.
A German reader expects "Äpfel" beside "Apfel"; a Swedish reader expects it after
"Zebra". `collate/2` gives a string the ICU collation PostgreSQL has for a locale, so
the database sorts as that reader would.

Ash reads custom expressions from the application config when it compiles, so
register the expression and recompile Ash:

```elixir
config :ash, :custom_expressions, [AshLocalize.Expressions.Collate]
```

```bash
mix deps.compile ash --force
```

Then sort by it, with a fixed locale or the reader's:

```elixir
Ash.Query.sort(query, [
  {Ash.Sort.expr_sort(collate(name, "sv"), :string), :asc}
])

Ash.Query.sort(query, [
  {Ash.Sort.expr_sort(collate(name, ^Localize.get_locale()), :string), :asc}
])
```

A comparison takes the collation of its collated side, so a filter reads the same
way:

```elixir
Ash.Query.filter(query, collate(name, "sv") > "Z")
```

The locale resolves to the nearest collation PostgreSQL has: `de-AT` sorts as `de`,
using `"de-x-icu"`. A PostgreSQL built with ICU, as the common distributions are,
creates these collations itself, so nothing has to be set up first.

The locale must be a value — a literal or a pinned variable — because PostgreSQL
takes a collation by name, not as a parameter. A locale that is not valid, a locale
that is a reference to another column, or a resource on another data layer makes the
read return `{:error, %Ash.Error.Query.InvalidArgument{}}`, rather than sort by some
other collation without saying so.

To build the expression yourself, in a calculation for example, use
`AshLocalize.Expressions.Collate.collated/2`.

## A collated sort without configuration

Registering `collate/2` is the host application's business, so a library built on Ash
cannot rely on it. `AshLocalize.Calculations.Collated` writes the same SQL from a
calculation, and needs no configuration:

```elixir
calculations do
  calculate :collated_name, :string, {AshLocalize.Calculations.Collated, field: :name} do
    argument :locale, :string, allow_nil?: true
  end
end
```

```elixir
MyApp.Media
|> Ash.Query.sort(collated_name: {%{locale: "sv"}, :asc})
|> Ash.Query.filter(collated_name(locale: "sv") > "Z")
|> Ash.read!()
```

Without a `:locale` argument it takes the locale by the rule every AshLocalize
calculation follows, `AshLocalize.Context`: the query's `:locale` context, the actor's
locale when the `:actor_locale` option is given, then the application default. A
locale that is not valid fails the read, as it does for `collate/2`.

Ash does not tell a calculation which data layer runs it, so unlike `collate/2` it
cannot refuse another one. Declare it only on an AshPostgres resource: a data layer
that evaluates expressions in Elixir, such as ETS, reads its value as `nil`.

## Durations

A `Localize.Duration` is an amount of time in calendar units — one month and two
days — such as the one `Localize.Duration.new/2` returns between two dates.
`AshLocalize.Types.Duration` stores it in an `interval` column, which keeps a month a
month rather than thirty days, and lets PostgreSQL add it to a date.

```elixir
attribute :stay, AshLocalize.Types.Duration
```

Ash's own `:duration` short name is Elixir's `Duration`, so this type has none and is
referenced by module. `mix ash_postgres.generate_migrations` writes the column as
`:interval`.

An `interval` keeps three components — months, days and time — so units within each
are interchangeable: ninety minutes is stored as one hour and thirty minutes. The two
are equal to the type, so writing one over the other is not a change. Days are never
folded into months, nor time into days, because PostgreSQL applies each separately
when it adds an interval to a date.

Format a loaded duration for the reader with `Localize.Duration.to_string/2`.

## Units

Unit attributes need nothing from this integration. A unit value is a plain number
in its category's base unit, so sorting, range filters and aggregates are native on
PostgreSQL as on every other data layer.

## Running the tests

The repository's own PostgreSQL tests are tagged `:postgres` and excluded by default.
With a PostgreSQL server running:

```bash
MIX_ENV=test mix ash_postgres.create
MIX_ENV=test mix ash_postgres.migrate
mix test --include postgres
```
