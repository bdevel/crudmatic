# The dummy app's model with a name of more than one word.
class PublishingHouse < ApplicationRecord
  include CrudmaticRecord

  has_many :books, dependent: :nullify

  validates :name, presence: true

  crudmatic :index_attributes, [:name]
  crudmatic :edit_attributes, [:name]
end
