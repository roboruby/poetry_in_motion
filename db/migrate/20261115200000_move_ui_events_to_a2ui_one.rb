# The surfaces written before Poetry 0.2.0 name no A2UI version, and are in
# neither dialect as they stand: a createSurface carries its components and
# data (1.0's shape) while bindings and calls are spelled path and call
# (v0.9's). This moves the stored log to 1.0: every event names the
# version, and inside components each binding becomes @path and each call
# @call. A list template's path (beside componentId), an updateDataModel's
# path and everything in the data model are not bindings and stay.
class MoveUiEventsToA2uiOne < ActiveRecord::Migration[8.1]
  VERSION = "1.0".freeze
  SPELLING = { "path" => "@path", "call" => "@call" }.freeze

  class Event < ActiveRecord::Base
    self.table_name = "ui_events"
  end

  def up
    rewrite { |payload| { "version" => VERSION }.merge(respelled(payload, SPELLING)) unless payload.key?("version") }
  end

  def down
    rewrite { |payload| respelled(payload.except("version"), SPELLING.invert) if payload["version"] == VERSION }
  end

  private

  def rewrite
    Event.find_each do |event|
      payload = event.payload.is_a?(String) ? JSON.parse(event.payload) : event.payload
      next unless payload.is_a?(Hash)

      changed = yield(payload)
      event.update_columns(payload: changed) if changed
    end
  end

  # The message with its components' bindings and calls respelled.
  def respelled(payload, spelling)
    payload.to_h do |kind, body|
      next [ kind, body ] unless body.is_a?(Hash) && body["components"].is_a?(Array)

      [ kind, body.merge("components" => body["components"].map { |component| walk(component, spelling) }) ]
    end
  end

  def walk(node, spelling)
    case node
    when Array then node.map { |entry| walk(entry, spelling) }
    when Hash
      keys = spelling.keys & node.keys
      binding = keys == [ spelling.keys.first ] && node.size == 1
      call = node.key?(spelling.keys.last) && node[spelling.keys.last].is_a?(String)
      node.to_h do |key, value|
        renamed = (binding && key == spelling.keys.first) || (call && key == spelling.keys.last) ? spelling[key] : key
        [ renamed, walk(value, spelling) ]
      end
    else node
    end
  end
end
