# Translations

This guide builds the translated part of a multi-site content system with
`AshLocalize.Translations`: sites that choose their own languages, media with a
translated name and description, and media categories. Each site writes its base
columns in its own default language and keeps every other language in one `jsonb`
column.

The storage model is `localize_translate`'s, so the same table can be read from Ecto
code with `Localize.Translate`. See
[Building translatable database systems](https://hexdocs.pm/localize_translate/translatable_database_systems.html)
for why translations live in one column rather than a table per resource.

## Step 1 — Dependencies and the repo

The extension compiles in when your application declares `localize_translate`. The
examples use AshPostgres, and `localize_sql` adds locale-aware sorting of translated
values — see [PostgreSQL](postgres.md):

```elixir
def deps do
  [
    {:ash_localize, "~> 0.1"},
    {:localize_translate, "~> 0.4"},
    {:ash_postgres, "~> 2.16"},
    {:localize_sql, "~> 2.0"}
  ]
end
```

The write changes run atomically on AshPostgres, which needs the `"ash-functions"`
extension. AshPostgres repos list it by default; check that yours does:

```elixir
defmodule MyApp.Repo do
  use AshPostgres.Repo, otp_app: :my_app

  def installed_extensions do
    ["ash-functions"]
  end
end
```

## Step 2 — A translated resource

Add the extension and a `translations` section naming the attributes to translate:

```elixir
defmodule MyApp.Media.Category do
  use Ash.Resource,
    domain: MyApp.Media,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshLocalize.Translations]

  postgres do
    table "media_categories"
    repo MyApp.Repo
  end

  translations do
    translates [:name]
    default_locale :en
    locales [:en, :es, :fr]
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true, constraints: [max_length: 80]
  end

  actions do
    defaults [:read, :destroy, create: [:name, :translations]]
  end
end
```

The extension adds three things:

- **A `:translations` attribute** of type `AshLocalize.Types.Translations`, stored as
  `jsonb`, that defaults to `%{}`. Use `container` in the section to give it another
  name.
- **A `translated_name` calculation**, one `translated_<field>` per translated
  attribute.
- **`__trans__/1`**, so `Localize.Translate.translate/2,3` can translate a loaded
  record.

`mix ash_postgres.generate_migrations` writes the column:

```elixir
add :translations, :map, null: false, default: %{}
```

## Step 3 — Writing translations

A create or update can set the whole map. Each locale is stored under its CLDR locale
id, and each value is held to its base attribute's type and constraints:

```elixir
iex> MyApp.Media.Category
...> |> Ash.Changeset.for_create(:create, %{
...>   name: "Landscape",
...>   translations: %{"es_ES" => %{name: "Paisaje"}, "fr" => %{"name" => "Paysage"}}
...> })
...> |> Ash.create!()
...> |> Map.fetch!(:translations)
%{"es" => %{"name" => "Paisaje"}, "fr" => %{"name" => "Paysage"}}
```

CLDR keeps no data of its own for a language's default region, so `es_ES` is stored
as `es`. A write is refused when a locale is not valid or not one the resource holds,
when it is the default locale (whose text belongs in the base attributes), when a
field is not translated, or when a value breaks its attribute's constraints. A `nil`
or empty value is dropped, so the base value shows through.

To change one locale and keep the others, add actions with the write changes:

```elixir
update :put_translation do
  argument :locale, :string, allow_nil?: false
  argument :translation, :map, allow_nil?: false
  change AshLocalize.Changes.PutTranslation
end

update :remove_translation do
  argument :locale, :string, allow_nil?: false
  change AshLocalize.Changes.RemoveTranslation
end
```

`PutTranslation` merges the values given into that locale, so fields not given keep
their translation, and a field given as `nil` or empty loses it:

```elixir
iex> category
...> |> Ash.Changeset.for_update(:put_translation, %{
...>   locale: "es",
...>   translation: %{"name" => "Paisajes"}
...> })
...> |> Ash.update!()
...> |> Map.fetch!(:translations)
%{"es" => %{"name" => "Paisajes"}, "fr" => %{"name" => "Paysage"}}
```

On AshPostgres both changes run atomically: the values are cast in Elixir and merged
into the column in the database, so two translators saving different locales of one
record at once both keep their work.

## Step 4 — Reading translations

Load the calculation with the locale to read. It follows the locale's CLDR parents and
falls back to the base attribute:

```elixir
iex> MyApp.Media.Category
...> |> Ash.Query.load(translated_name: %{locale: "es-419"})
...> |> Ash.read_one!()
...> |> Map.fetch!(:translated_name)
"Paisajes"
```

`es-419` has no translation of its own, so the chain moves on to `es`. A locale with no
translation, one the resource does not hold, or one that is not valid, reads the base
attribute.

Without a `:locale` argument the calculation resolves its locale by the rule every
AshLocalize calculation follows, `AshLocalize.Context`: the query's `:locale` context,
then the actor's locale when the `translations` section sets `actor_locale`, then
`AshLocalize.default_locale/0`. The `Format*` calculations follow the same rule, so a
translated name and a formatted price loaded by one query are in the same locale. The
process locale set by `Localize.put_locale/1`, which a plug such as
`Localize.Plug.PutLocale` sets from the request, is not read: calculations may run in
other processes, where it would not be set. Copy it into the query's context instead:

```elixir
iex> Localize.put_locale(:fr)
iex> MyApp.Media.Category
...> |> Ash.Query.set_context(%{locale: Localize.get_locale()})
...> |> Ash.Query.load(:translated_name)
...> |> Ash.read_one!()
...> |> Map.fetch!(:translated_name)
"Paysage"
```

A resource whose readers carry their language can take it from the actor instead, for
its translated values and, given the same extractor, its formatted ones:

```elixir
translations do
  translates [:name]
  default_locale :en
  actor_locale {MyApp.Accounts, :locale_of}
end
```

The calculation is an expression, so it filters and sorts too, and AshPostgres runs it
in SQL. With `localize_sql` as a dependency a string there takes the ICU collation of
the requested locale, through `AshLocalize.Expressions.Collate.collated/2`, so a French
sort and comparison follow French rules rather than the column's:

```elixir
MyApp.Media.Category
|> Ash.Query.filter(translated_name(locale: "fr") == "Paysage")
|> Ash.Query.sort(translated_name: {%{locale: "fr"}, :asc})
|> Ash.read!()
```

A loaded record can also be translated in memory, related records included:

```elixir
iex> Localize.Translate.translate(category, :name, "fr-CA")
"Paysage"
```

## Step 5 — Languages chosen per site

A site picks its own default language, which its base columns are written in, and the
other languages it publishes. Give `default_locale` and `locales` functions instead of
values:

```elixir
defmodule MyApp.Media.Item do
  use Ash.Resource,
    domain: MyApp.Media,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshLocalize.Translations]

  postgres do
    table "media"
    repo MyApp.Repo
  end

  multitenancy do
    strategy :attribute
    attribute :site_id
  end

  translations do
    translates [:name, :description]
    default_locale {MyApp.Sites, :default_locale, []}
    locales {MyApp.Sites, :locales, []}
  end

  attributes do
    uuid_primary_key :id
    attribute :site_id, :uuid, allow_nil?: false, public?: true
    attribute :name, :string, public?: true, constraints: [max_length: 255]
    attribute :description, :string, public?: true
  end

  relationships do
    belongs_to :category, MyApp.Media.Category, public?: true
  end

  actions do
    defaults [:read, :destroy, create: [:name, :description, :translations, :category_id]]

    update :put_translation do
      argument :locale, :string, allow_nil?: false
      argument :translation, :map, allow_nil?: false
      change AshLocalize.Changes.PutTranslation
      require_atomic? false
    end
  end
end
```

`default_locale` is called with the record, and `locales` with the changeset:

```elixir
defmodule MyApp.Sites do
  def default_locale(%{site_id: site_id}) do
    site_id
    |> site()
    |> Map.fetch!(:default_locale)
  end

  def default_locale(nil) do
    nil
  end

  def locales(%Ash.Changeset{tenant: site_id}) do
    site_id
    |> site()
    |> Map.fetch!(:locales)
  end

  defp site(site_id) do
    # Read the site's languages, from a cache rather than the database on every call.
    MyApp.SiteCache.fetch!(site_id)
  end
end
```

Every write is held to these functions: a whole-map write by a validation the
extension adds, and a one-locale write by `PutTranslation`. A query has no record, so
with attribute multitenancy the calculation calls `default_locale` with a record that
holds just the tenant, and the same function serves both. A French site therefore reads
its base columns for French and its translations for every other language, and an
English site the reverse.

That is why `default_locale` should read nothing but the tenant attribute.
`Localize.Translate.translate/3` calls it with the whole record, but the calculation
calls it with a record whose other attributes are all `nil`, so a default that depends
on any other attribute gives the two different answers. Without attribute multitenancy
the calculation calls it with `nil`; pass the default in the query's `:default_locale`
context instead:

```elixir
MyApp.Media.Item
|> Ash.Query.set_context(%{default_locale: site.default_locale})
|> Ash.Query.load(translated_name: %{locale: "fr"})
|> Ash.read!()
```

A read with no tenant, such as an administrator's listing that bypasses multitenancy,
spans sites with different defaults, and no one record holds them. Give the
`translations` section a `tenants` function returning the values the tenant attribute
takes, and each row is read in its own site's default, resolved by the same
`default_locale` function:

```elixir
translations do
  translates [:name]
  default_locale {MyApp.Sites, :default_locale, []}
  locales {MyApp.Sites, :locales, []}
  tenants {MyApp.Sites, :site_ids, []}
end
```

The calculation then branches on the tenant attribute, one branch per distinct default
locale, so it still filters and sorts in SQL. A row whose tenant the function does not
return is read with no default locale.

A default locale that is a function needs the record, which an atomic update may not
have, so `PutTranslation` runs in Elixir for such a resource and its action needs
`require_atomic? false`.

Changing a site's default language later leaves its base columns in the old language.
`AshLocalize.Changes.RebaseTranslations` moves the text: the base value of each
translated attribute goes into the old default's translations, and the new default's
translation, where there is one, comes out of the translations into the base attribute.
An attribute with no translation in the new default keeps its base value, so every
reader sees what they saw before. Give the action the old default as its argument:

```elixir
update :rebase_translations do
  argument :from, :string, allow_nil?: false
  change AshLocalize.Changes.RebaseTranslations
  require_atomic? false
end
```

The new default is what `default_locale` answers for the record, so change the site's
languages first, then rebase every record of the site in one bulk update:

```elixir
Ash.bulk_update!(MyApp.Media.Item, :rebase_translations, %{from: "en"},
  tenant: site.id,
  strategy: [:stream]
)
```

The old default's text is written as a translation, so the old default must still be
one of the site's locales when the rebase runs. Remove it afterwards, if the site drops
it, with `RemoveTranslation`.

## Step 6 — Field policies and selected attributes

A translated attribute's text lives in two more places: the translations attribute
holds it and the `translated_<field>` calculation reads it. A field policy that hides
the attribute must hide those too, or the policy shows what it means to hide:

```elixir
field_policies do
  field_policy [:name, :translations, :translated_name] do
    authorize_if actor_attribute_equals(:role, :editor)
  end

  field_policy :* do
    authorize_if always()
  end
end
```

The extension's verifier reports a field policy that names a translated attribute but
leaves its translations attribute or calculation to another policy, such as a
catch-all. It reports this as a compile-time warning, so it fails a build compiled with
`--warnings-as-errors`.

`Localize.Translate.translate/2,3` read the translations attribute of a loaded record.
A query that selects attributes explicitly must include it, or the record carries
`%Ash.NotLoaded{}` there and every translation reads as the base value. The calculation
reads the column itself, so it needs no such care, and is the better way to read a
translated value in a query.

## Step 7 — Beside other extensions

The extension adds its attribute and calculations in a Spark transformer that runs
after Ash adds `belongs_to` attributes and before Ash caches the attributes and
defaults the accepted inputs. Extensions that add attributes of their own sit beside it:

* **AshPaperTrail** copies the resource's attributes into its version resource in a
  transformer that runs after every other one, so the version resource has the
  translations attribute, with its type and constraints.

* **AshArchival** adds `archived_at` and hides archived rows, and the translations
  attribute, the calculations and the write changes work on the rows it leaves.

An extension that adds an attribute you want translated must run first: its
transformer declares `before?(AshLocalize.Translations.Transformers.AddTranslations)`.
Without that, Spark orders the two by chance, and an attribute added afterwards is
reported as one the resource does not define.

## Step 8 — What runs where

| Feature | AshPostgres | Other data layers |
|---|---|---|
| `translated_<field>` load, filter and sort | In SQL | In memory |
| Sort and compare by the locale's collation | ICU collation, with `localize_sql` | Code point order |
| Whole-map writes | Validated, any action | Validated, any action |
| `PutTranslation` and `RemoveTranslation` | Atomic | `require_atomic? false` |
| A function `default_locale` | `PutTranslation` needs `require_atomic? false` | `require_atomic? false` |
| `RebaseTranslations` | `require_atomic? false` | `require_atomic? false` |

## Where to next

- `AshLocalize.Translations` — the `translations` section's options.
- [`Localize.Translate`](https://hexdocs.pm/localize_translate/Localize.Translate.html)
  — the in-memory API, `locale_chain/2` and `default_locale/1`.
