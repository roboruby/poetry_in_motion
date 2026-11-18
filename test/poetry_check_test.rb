require "test_helper"

# Written by poetry:install - this file is yours. It holds the suite to
# `bin/rails poetry:check`: a component call that cannot render (an
# unknown option, a missing slot, an icon the set does not have) fails
# here, whoever or whatever made the change. Delete it to opt out.
class PoetryCheckTest < ActiveSupport::TestCase
  test "the app's templates pass poetry check" do
    skip "add herb to the Gemfile's test group to check templates here" unless Poetry::Core::CSS::TemplateClasses.available?

    errors = Poetry::Ui::CheckCatalog.errors(root: Rails.root)

    assert_empty errors.map(&:to_s), "bin/rails poetry:check lists these with their fixes"
  end
end
