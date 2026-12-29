require "test_helper"

class CrudmaticRecordTest < ActiveSupport::TestCase
  test "a model class keeps its own name as to_s" do
    assert_equal "PublishingHouse", PublishingHouse.to_s
  end

  test "an association to a model with a name of more than one word resolves" do
    assert_equal PublishingHouse, Book.reflect_on_association(:publishing_house).klass
  end

  test "crud_title is the name for people to read" do
    assert_equal "Publishing House", PublishingHouse.crud_title
    assert_equal "Book", Book.crud_title
  end

  test "a record with nothing to call it uses the readable name and its id" do
    assert_equal "Publishing House #7", PublishingHouse.new(id: 7).to_s
  end
end
