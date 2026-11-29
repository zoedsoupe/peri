defmodule Peri.ValidationPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Peri.Property.SchemaGenerators, as: Gen

  property "integer constraint oracle" do
    check all(
            n <- StreamData.integer(-100..100),
            b <- StreamData.integer(-50..50),
            b2 <- StreamData.integer(b..(b + 40)),
            step <- StreamData.member_of([2, 3, 5, 7]),
            max_runs: 60
          ) do
      assert Peri.conforms?({:integer, {:gt, b}}, n) == n > b
      assert Peri.conforms?({:integer, {:gte, b}}, n) == n >= b
      assert Peri.conforms?({:integer, {:lt, b}}, n) == n < b
      assert Peri.conforms?({:integer, {:lte, b}}, n) == n <= b
      assert Peri.conforms?({:integer, {:eq, b}}, n) == (n == b)
      assert Peri.conforms?({:integer, {:neq, b}}, n) == (n != b)

      assert Peri.conforms?({:integer, {:range, {b, b2}}}, n) ==
               (n >= b and n <= b2)

      assert Peri.conforms?({:integer, {:multiple_of, step}}, n) ==
               (rem(n, step) == 0)
    end
  end

  property "float constraint oracle" do
    check all(
            x <- StreamData.float(min: -100.0, max: 100.0),
            b <- StreamData.float(min: -50.0, max: 50.0),
            delta <- StreamData.float(min: 0.0, max: 40.0),
            max_runs: 60
          ) do
      assert Peri.conforms?({:float, {:gt, b}}, x) == x > b
      assert Peri.conforms?({:float, {:gte, b}}, x) == x >= b
      assert Peri.conforms?({:float, {:lt, b}}, x) == x < b
      assert Peri.conforms?({:float, {:lte, b}}, x) == x <= b
      assert Peri.conforms?({:float, {:eq, b}}, x) == (x == b)
      assert Peri.conforms?({:float, {:neq, b}}, x) == (x != b)

      assert Peri.conforms?({:float, {:range, {b, b + delta}}}, x) ==
               (x >= b and x <= b + delta)
    end
  end

  property "string length constraint oracle (including unicode)" do
    check all(
            s <- StreamData.string(:printable, max_length: 20),
            min <- StreamData.integer(0..10),
            max <- StreamData.integer(min..(min + 10)),
            max_runs: 60
          ) do
      assert Peri.conforms?({:string, [min: min, max: max]}, s) ==
               (String.length(s) >= min and String.length(s) <= max)

      assert Peri.conforms?({:string, {:eq, s}}, s) == true
    end
  end

  property "list constraint oracle" do
    check all(
            xs <- StreamData.list_of(StreamData.integer(-5..5), max_length: 8),
            min <- StreamData.integer(0..4),
            max <- StreamData.integer(min..(min + 4)),
            unique <- StreamData.boolean(),
            max_runs: 60
          ) do
      expected =
        length(xs) >= min and length(xs) <= max and
          (not unique or length(Enum.uniq(xs)) == length(xs))

      assert Peri.conforms?({:list, :integer, [min: min, max: max, unique: unique]}, xs) ==
               expected
    end
  end

  property "validate/2 is idempotent on valid samples" do
    check all(schema <- Gen.map_schema(1), max_runs: 50) do
      sample = generated_sample!(schema)

      assert {:ok, out} = Peri.validate(schema, sample)
      assert {:ok, ^out} = Peri.validate(schema, out)
    end
  end

  property "conforms?/2 agrees with validate/2 on arbitrary terms" do
    check all(
            schema <- Gen.map_schema(1),
            term <- StreamData.term(),
            max_runs: 75
          ) do
      assert Peri.conforms?(schema, term) ==
               match?({:ok, _}, Peri.validate(schema, term))
    end
  end

  property "strict mode strips unknown keys while permissive mode preserves them" do
    extra_values =
      StreamData.one_of([
        StreamData.integer(),
        StreamData.string(:alphanumeric)
      ])

    check all(
            schema <- Gen.map_schema(1),
            extra_val <- extra_values,
            max_runs: 50
          ) do
      sample = generated_sample!(schema)

      with_extra =
        Map.merge(sample, %{
          :extra_unknown_atom => extra_val,
          "extra_unknown_str" => extra_val
        })

      assert Peri.validate(schema, with_extra, mode: :strict) ==
               Peri.validate(schema, sample)

      assert {:ok, perm} = Peri.validate(schema, with_extra, mode: :permissive)
      assert perm[:extra_unknown_atom] == extra_val
      assert perm["extra_unknown_str"] == extra_val
    end
  end

  property "stringified keys validate equivalently to atom keys" do
    check all(schema <- Gen.map_schema(1), max_runs: 50) do
      sample = generated_sample!(schema)

      assert {:ok, _} = Peri.validate(schema, stringify_keys(sample))
    end
  end

  property "validate/2 and validate_schema/1 never raise on arbitrary terms (totality)" do
    check all(term <- StreamData.term(), max_runs: 75) do
      schema_result = Peri.validate_schema(term)
      validation_result = Peri.validate(%{a: {:required, :integer}, b: {:list, :string}}, term)

      assert match?({:ok, _}, schema_result) or match?({:error, _}, schema_result)
      assert match?({:ok, _}, validation_result) or match?({:error, _}, validation_result)
    end
  end

  defp generated_sample!(schema) do
    {:ok, generator} = Peri.generate(schema)
    generator |> Enum.take(1) |> hd()
  end

  defp stringify_keys(%_{} = struct), do: struct

  defp stringify_keys(map) when is_map(map) do
    Map.new(map, fn {key, value} ->
      key = if is_atom(key), do: Atom.to_string(key), else: key
      {key, stringify_keys(value)}
    end)
  end

  defp stringify_keys(list) when is_list(list), do: Enum.map(list, &stringify_keys/1)
  defp stringify_keys(value), do: value
end
