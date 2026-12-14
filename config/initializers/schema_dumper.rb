# ANALYZE keeps what it learns about the tables in tables of its own. They
# are SQLite's and not the app's, so the schema dump leaves them out.
ActiveSupport.on_load(:active_record) do
  ActiveRecord::SchemaDumper.ignore_tables |= [ /\Asqlite_stat/ ]
end
