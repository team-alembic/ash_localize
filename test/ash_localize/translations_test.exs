defmodule AshLocalize.TranslationsTest do
  use ExUnit.Case, async: true

  test "the extension module is documented" do
    {:docs_v1, _anno, _language, _format, %{"en" => moduledoc}, _metadata, _docs} =
      Code.fetch_docs(AshLocalize.Translations)

    assert moduledoc =~ "Localize.Translate"
  end
end
