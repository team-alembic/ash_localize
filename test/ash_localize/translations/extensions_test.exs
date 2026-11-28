defmodule AshLocalize.Translations.ExtensionsTest do
  # The translations extension beside others that add attributes: stand-ins in
  # test/support for AshPaperTrail (a snapshot of the attributes, taken after every
  # other transformer) and AshArchival (an `archived_at` attribute and a preparation
  # hiding archived rows), and an extension adding an attribute the resource translates.
  # Each resource lists the extensions in the other order, since Spark orders
  # transformers no declaration relates by chance.
  use ExUnit.Case, async: true

  alias Ash.Resource.Info
  alias AshLocalize.Test.{AttributeSnapshot, ExtendedMedia, ExtendedMediaReversed}

  for resource <- [ExtendedMedia, ExtendedMediaReversed] do
    describe inspect(resource) do
      @resource resource

      test "has its own attributes, the added ones and the translations attribute" do
        names = @resource |> Info.attributes() |> Enum.map(& &1.name)

        for name <- [:id, :name, :title, :archived_at, :translations] do
          assert name in names
        end

        assert Info.calculation(@resource, :translated_name)
        assert Info.calculation(@resource, :translated_title)
      end

      test "a snapshot taken after every transformer holds the translations attribute" do
        assert {:translations, AshLocalize.Types.Translations, constraints} =
                 List.keyfind(AttributeSnapshot.snapshot(@resource), :translations, 0)

        assert Keyword.keys(constraints[:fields]) == [:name, :title]
      end

      test "accepts the translations attribute by default, beside the added attributes" do
        accept = Info.action(@resource, :create).accept

        assert :translations in accept
        assert :archived_at in accept
      end

      test "translates an attribute another extension adds" do
        record =
          @resource
          |> Ash.Changeset.for_create(:create, %{
            name: "Photo",
            title: "Sunset",
            translations: %{"es" => %{"name" => "Foto", "title" => "Atardecer"}}
          })
          |> Ash.create!()

        loaded =
          Ash.load!(record, translated_name: %{locale: "es"}, translated_title: %{locale: "es"})

        assert loaded.translated_name == "Foto"
        assert loaded.translated_title == "Atardecer"

        assert {:error, error} =
                 @resource
                 |> Ash.Changeset.for_create(:create, %{
                   translations: %{"es" => %{"subtitle" => "Atardecer"}}
                 })
                 |> Ash.create()

        assert Exception.message(error) =~ "subtitle"
      end

      test "writes, reads and hides archived rows with both extensions at work" do
        record =
          @resource
          |> Ash.Changeset.for_create(:create, %{name: "Photo"})
          |> Ash.create!()

        record =
          record
          |> Ash.Changeset.for_update(:put_translation, %{
            locale: "fr",
            translation: %{"name" => "Image"}
          })
          |> Ash.update!()

        assert record.translations == %{"fr" => %{"name" => "Image"}}

        names = fn ->
          @resource
          |> Ash.Query.load(translated_name: %{locale: "fr"})
          |> Ash.read!()
          |> Enum.map(& &1.translated_name)
        end

        assert names.() == ["Image"]

        record
        |> Ash.Changeset.for_update(:archive, %{})
        |> Ash.update!()

        assert names.() == []
      end
    end
  end
end
