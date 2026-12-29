require "test_helper"
require "rake"

# THE REN'PY AND PICTURE TASKS ARE REMOVED with the front end they served. Asked
# for by removing every Ren'Py front end from this app; a task that is named
# here would still build or spend.
class RenpyRemovedTasksTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("lab:realization:draw")
  end

  test "no renpy or art task is defined" do
    assert_not Rake::Task.task_defined?("renpy:build")
    assert_not Rake::Task.task_defined?("renpy:export")
    assert_not Rake::Task.task_defined?("art:generate")
    assert_not Rake::Task.task_defined?("art:prompts")
  end
end
