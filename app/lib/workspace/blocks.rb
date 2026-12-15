module Workspace
  # The blocks a prepared screen is assembled from, written in the same
  # component vocabulary the analyst composes with: a row of headline
  # totals, a chart in a card, a table in a card. Each block adds its
  # components and answers the id of its outermost one; #surface stacks the
  # blocks that were added, in order, under the root.
  class Blocks
    NUMBERS = ActiveSupport::NumberHelper

    attr_reader :components, :data

    def initialize
      @components = []
      @data = {}
      @blocks = []
    end

    # A value short enough for a Stat: $7.49B, 50,000, 8.54%.
    #
    # @param format [String] currency | integer | number | percent
    def self.compact(value, format)
      number = value.to_f
      case format.to_s
      when "currency"
        if number >= 1e9 then format("$%.2fB", number / 1e9)
        elsif number >= 1e6 then format("$%.2fM", number / 1e6)
        elsif number >= 1e4 then "$#{(number / 1e3).round(1).to_s.delete_suffix(".0")}K"
        else NUMBERS.number_to_currency(number)
        end
      when "percent" then "#{number.round(2)}%"
      when "integer" then NUMBERS.number_to_delimited(number.round)
      else NUMBERS.number_to_delimited(number.round(2))
      end
    end

    # A row of Stats.
    #
    # @param stats [Array<Hash>] label:, value:, description:
    def totals(stats)
      ids = stats.each_with_index.map do |stat, index|
        add("stat-#{index + 1}", "Stat", label: stat[:label], value: stat[:value], description: stat[:description])
      end
      block add("totals", "Grid", columns: ids.size.clamp(2, 4), children: ids)
    end

    # A Chart under its heading, in a Card. The data is a path into the
    # surface's data model.
    #
    # @param kind [String] area | line | bar | donut | pie
    def chart(id, title:, kind:, path:, x:, value:, label:, horizontal: false, height: nil, center: nil)
      props = { kind: kind, data: { "@path" => path }, label: title }
      if Screen::ROUND.include?(kind)
        props.merge!(nameKey: x, valueKey: value, centerLabel: center&.first, centerSubtitle: center&.last)
      else
        props.merge!(x: x, series: [ { "key" => value, "label" => label } ], horizontal: horizontal || nil, height: height)
      end
      heading = add("#{id}-title", "Text", text: "### #{title}")
      block add("#{id}-card", "Card", child: add("#{id}-column", "Column", children: [ heading, add(id, "Chart", **props) ]))
    end

    # A Table in a Card.
    #
    # @param columns [Array<Hash>] key:, label:, format:, align:
    def table(id, path:, columns:, caption: nil)
      table = add(id, "Table", rows: { "@path" => path }, caption: caption, maxHeight: true,
                               columns: columns.map { |column| column.compact.stringify_keys })
      block add("#{id}-card", "Card", child: table)
    end

    # Several blocks side by side: the ids are taken out of the stack and
    # put in a grid that takes their place. One block alone stays as it is.
    def beside(*ids, columns: 2)
      ids = ids.compact
      return ids.first if ids.size < 2

      @blocks -= ids
      block add("row-#{@blocks.size + 1}", "Grid", columns: columns, children: ids)
    end

    # A key of the data model: rows given outright, or a reference to a
    # tool's latest result, which the composer copies in.
    def bind(key, rows = nil, from: nil, at: "rows")
      @data[key] = rows || { "fromTool" => from, "key" => at }
      "/#{key}"
    end

    # @return [Hash] components: and data:, the root a Column of the blocks
    def surface
      add("root", "Column", children: @blocks)
      { components: components, data: data }
    end

    private

    def add(id, component, **props)
      @components << { "id" => id, "component" => component }.merge(props.compact.deep_stringify_keys)
      id
    end

    def block(id)
      @blocks << id
      id
    end
  end
end
