defmodule AshLocalize.Translations.RepairTest do
  # A row stored before the rules were enforced, or before a constraint, a field or
  # the locales changed, must not block writes to its other locales, and must be
  # repairable one locale at a time.
  use AshLocalize.Test.DataCase, async: true

  alias AshLocalize.Test.{PgMedia, Repo, TenantMedia}

  defp insert_raw(table, columns, values) do
    placeholders = Enum.map_join(1..length(values), ", ", &"$#{&1}")

    Repo.query!(
      "INSERT INTO #{table} (#{Enum.join(columns, ", ")}) VALUES (#{placeholders})",
      values
    )
  end

  defp put(record, locale, translation) do
    record
    |> Ash.Changeset.for_update(:put_translation, %{locale: locale, translation: translation})
    |> Ash.update()
  end

  defp remove(record, locale) do
    record
    |> Ash.Changeset.for_update(:remove_translation, %{locale: locale})
    |> Ash.update()
  end

  describe "a row that breaks the literal rules" do
    setup do
      insert_raw("pg_media", ["id", "name", "translations"], [
        Ecto.UUID.dump!(Ecto.UUID.generate()),
        "Photo",
        %{
          "de" => %{"name" => "Foto"},
          "en" => %{"name" => "Photo"},
          "es" => %{"name" => String.duplicate("x", 30)},
          "fr" => %{"title" => "no longer translated"}
        }
      ])

      [record: Ash.read_one!(PgMedia)]
    end

    test "accepts a write to another locale and keeps the rest as stored", %{record: record} do
      assert {:ok, updated} = put(record, "fr", %{"name" => "Photo FR"})

      assert updated.translations["fr"] == %{"name" => "Photo FR"}
      assert updated.translations["de"] == %{"name" => "Foto"}
      assert updated.translations["en"] == %{"name" => "Photo"}
    end

    test "removes the bad locales one at a time", %{record: record} do
      assert {:ok, record} = remove(record, "de")
      assert {:ok, record} = remove(record, "en")
      refute Map.has_key?(record.translations, "de")
      refute Map.has_key?(record.translations, "en")
    end

    test "still validates the locale being written", %{record: record} do
      assert {:error, _error} = put(record, "es", %{"description" => "Una foto"})
      assert {:ok, updated} = put(record, "es", %{"name" => "Foto"})
      assert updated.translations["es"] == %{"name" => "Foto"}
    end
  end

  describe "a row that breaks a site's rules" do
    test "accepts writes to the site's locales and removes the bad ones" do
      insert_raw("pg_tenant_media", ["id", "site_id", "name", "translations"], [
        Ecto.UUID.dump!(Ecto.UUID.generate()),
        "fr-site",
        "Bonjour",
        %{"fr" => %{"name" => "Salut"}, "es" => %{"name" => "Hola"}}
      ])

      record = Ash.read_one!(TenantMedia, tenant: "fr-site")

      assert {:ok, record} = put(record, "en", %{"name" => "Hello"})
      assert {:ok, record} = remove(record, "fr")
      assert {:ok, record} = remove(record, "es")
      assert Ash.reload!(record).translations == %{"en" => %{"name" => "Hello"}}
    end
  end
end
