defmodule AshLocalize.Test.SoftArchive do
  @moduledoc false
  # Stands in for AshArchival: adds an `archived_at` attribute and a preparation that
  # hides archived rows, in a transformer ordered as AshArchival orders its own.

  defmodule HideArchived do
    @moduledoc false
    use Ash.Resource.Preparation

    require Ash.Query

    @impl Ash.Resource.Preparation
    def prepare(query, _opts, _context) do
      Ash.Query.filter(query, is_nil(archived_at))
    end
  end

  defmodule Transformer do
    @moduledoc false
    use Spark.Dsl.Transformer

    alias Ash.Resource.Builder

    @impl Spark.Dsl.Transformer
    def after?(transformer) do
      transformer == Ash.Resource.Transformers.SetPrimaryActions
    end

    @impl Spark.Dsl.Transformer
    def before?(transformer) do
      transformer in [Ash.Resource.Transformers.DefaultAccept, Ash.Resource.Transformers.SetTypes]
    end

    @impl Spark.Dsl.Transformer
    def transform(dsl) do
      with {:ok, dsl} <-
             Builder.add_new_attribute(dsl, :archived_at, :utc_datetime_usec, public?: true) do
        Builder.add_preparation(dsl, HideArchived)
      end
    end
  end

  use Spark.Dsl.Extension, transformers: [Transformer]
end
