defmodule Peri.CodecPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  @atom_pool [:alpha, :beta, :gamma, :delta, :ready, :paused]

  property "string integer codecs round-trip arbitrary integers" do
    check all(value <- StreamData.integer(), max_runs: 75) do
      schema = %{value: {:coerce, :string, :integer}}

      assert {:ok, encoded} = Peri.encode(schema, %{value: value})
      assert {:ok, decoded} = Peri.decode(schema, encoded)
      assert decoded == %{value: value}
    end
  end

  property "string float codecs round-trip arbitrary floats exactly" do
    check all(value <- StreamData.float(), max_runs: 75) do
      schema = %{value: {:coerce, :string, :float}}

      assert {:ok, encoded} = Peri.encode(schema, %{value: value})
      assert {:ok, decoded} = Peri.decode(schema, encoded)
      assert decoded.value == value
    end
  end

  property "string boolean codecs round-trip arbitrary booleans" do
    check all(value <- StreamData.boolean(), max_runs: 75) do
      schema = %{value: {:coerce, :string, :boolean}}

      assert {:ok, encoded} = Peri.encode(schema, %{value: value})
      assert {:ok, decoded} = Peri.decode(schema, encoded)
      assert decoded == %{value: value}
    end
  end

  property "string temporal codecs round-trip generated temporal values" do
    temporal_schema = %{
      date: {:coerce, :string, :date},
      time: {:coerce, :string, :time},
      datetime: {:coerce, :string, :datetime},
      naive_datetime: {:coerce, :string, :naive_datetime}
    }

    {:ok, temporal_values} =
      Peri.generate(%{
        date: :date,
        time: :time,
        datetime: :datetime,
        naive_datetime: :naive_datetime
      })

    check all(value <- temporal_values, max_runs: 75) do
      assert {:ok, encoded} = Peri.encode(temporal_schema, value)
      assert {:ok, decoded} = Peri.decode(temporal_schema, encoded)
      assert decoded == value
    end
  end

  property "string atom codecs round-trip atoms from a fixed pool" do
    check all(value <- StreamData.member_of(@atom_pool), max_runs: 75) do
      schema = %{value: {:coerce, :string, :atom}}

      assert {:ok, encoded} = Peri.encode(schema, %{value: value})
      assert {:ok, decoded} = Peri.decode(schema, encoded)
      assert decoded == %{value: value}
    end
  end

  property "nested maps and lists of coerced integers round-trip" do
    schema = %{
      groups:
        {:list,
         %{
           scores: {:list, {:coerce, :string, :integer}}
         }}
    }

    check all(
            scores <- StreamData.list_of(StreamData.integer(), max_length: 10),
            max_runs: 75
          ) do
      value = %{groups: [%{scores: scores}]}

      assert {:ok, encoded} = Peri.encode(schema, value)
      assert {:ok, decoded} = Peri.decode(schema, encoded)
      assert decoded == value
    end
  end

  property "decode is idempotent for already-typed nested values" do
    schema = %{
      page: {:coerce, :string, :integer},
      enabled: {:coerce, :string, :boolean},
      scores: {:list, {:coerce, :string, :integer}}
    }

    check all(
            value <-
              StreamData.fixed_map(
                page: StreamData.integer(),
                enabled: StreamData.boolean(),
                scores: StreamData.list_of(StreamData.integer(), max_length: 10)
              ),
            max_runs: 75
          ) do
      assert Peri.decode(schema, value) == {:ok, value}
    end
  end

  property "{:encode, fun} is inert under validate/decode and runs under encode" do
    schema = %{name: {:string, {:encode, &String.upcase/1}}}

    check all(value <- StreamData.string(:printable), max_runs: 75) do
      data = %{name: value}

      assert Peri.validate(schema, data) == {:ok, data}
      assert Peri.decode(schema, data) == {:ok, data}
      assert Peri.encode(schema, data) == {:ok, %{name: String.upcase(value)}}
    end
  end

  property "{:transform, fun} runs under validate/decode and is skipped by encode" do
    schema = %{number: {:integer, {:transform, &(&1 * 2)}}}

    check all(value <- StreamData.integer(), max_runs: 75) do
      data = %{number: value}

      assert Peri.validate(schema, data) == {:ok, %{number: value * 2}}
      assert Peri.decode(schema, data) == {:ok, %{number: value * 2}}
      assert Peri.encode(schema, data) == {:ok, data}
    end
  end

  property "decode rejects non-coercible alphabetic strings without raising" do
    check all(value <- non_coercible_string(), max_runs: 75) do
      for target <- [:integer, :float, :boolean, :date] do
        schema = %{value: {:coerce, :string, target}}

        assert {:error, [_ | _]} = Peri.decode(schema, %{value: value})
      end
    end
  end

  defp non_coercible_string do
    StreamData.string(?a..?z, min_length: 1, max_length: 12)
    |> StreamData.filter(&(&1 not in ["true", "false"]))
  end
end
