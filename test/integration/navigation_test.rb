require "test_helper"

# A controller whose name is not its model's name.
class WritersController < ApplicationController
  include CrudmaticControllerMethods
  crudmatic_controller_for Author
end

module Admin
  class AuthorsController < ApplicationController
    include CrudmaticControllerMethods
    crudmatic_controller_for Author
  end

  class BooksController < ApplicationController
    include CrudmaticControllerMethods
    crudmatic_controller_for Book
  end
end

class NavigationTest < ActionDispatch::IntegrationTest
  setup do
    @house = PublishingHouse.create!(name: "Penguin")
    @author = Author.create!(name: "Jane Austen")
    # Ids that differ from the author's, so that a link to the wrong record shows.
    @category = Category.create!(id: 501, name: "Novels")
    @book = Book.create!(id: 901, title: "Emma", isbn: "9780141439587", publication_year: 1815,
      author: @author, category: @category, publishing_house: @house)
  end

  %i[bootstrap tailwind].each do |framework|
    test "#{framework}: an association links to its own controller" do
      with_framework(framework) do
        get "/books/901"
        assert_response :success
        assert_select "a[href='/authors/#{@author.id}']", text: "Jane Austen"
        assert_select "a[href='/categories/501']", text: "Novels"
        assert_select "a[href='/publishing_houses/#{@house.id}']", text: "Penguin"
      end
    end

    test "#{framework}: the actions of a nested listing go to the listed records" do
      with_framework(framework) do
        get "/authors/#{@author.id}"
        assert_response :success
        assert_select ".crud-listing a[href='/books/901']"
        assert_select ".crud-listing a[href='/books/901/edit']"
        assert_select ".crud-listing form[action='/books/901'] input[name=_method][value=delete]"
        assert_select "form[action='/books/bulk']"
        assert_select "form[action='/authors/901'], form[action='/authors/bulk']", false
      end
    end

    test "#{framework}: a nested listing offers no action that has no route" do
      with_framework(framework) do
        with_routes(proc { resources :authors; resources :books, only: :index }) do
          get "/authors/#{@author.id}"
          assert_response :success
          assert_select ".crud-listing", text: /Emma/
          assert_select ".crud-listing a[role=button], .crud-listing form, .bulk-checkbox", false
        end
      end
    end

    test "#{framework}: titles and notices use the readable name" do
      with_framework(framework) do
        get "/publishing_houses"
        assert_select "h2", text: "Publishing Houses"
        get "/publishing_houses/new"
        assert_select "h2", text: "New Publishing House"
        post "/publishing_houses", params: { publishing_house: { name: "Faber" } }
        assert_redirected_to "/publishing_houses/#{PublishingHouse.last.id}"
        assert_equal "Publishing House was successfully created.", flash[:notice]
      end
    end
  end

  test "a controller with another name keeps the links to its own model" do
    with_routes(proc { resources :writers, :books, :authors }) do
      get "/writers/#{@author.id}"
      assert_response :success
      assert_select "a[href='/writers/#{@author.id}/edit']"
      assert_select ".crud-listing a[href='/books/901']"
    end
  end

  test "links stay in the namespace of the current controller" do
    with_routes(proc { namespace(:admin) { resources :authors, :books }; resources :authors, :books }) do
      get "/admin/authors/#{@author.id}"
      assert_response :success
      assert_select "a[href='/admin/authors/#{@author.id}/edit']"
      assert_select ".crud-listing a[href='/admin/books/901']"
    end
  end

  private

  # Replaces the routes in the application's own route set, because the
  # controllers' url_for does not see the set that with_routing swaps in.
  def with_routes(routes)
    Rails.application.routes.draw do
      instance_exec(&routes)
      # The dummy layout links to these.
      resources :categories, only: :index
      root "books#index"
    end
    yield
  ensure
    Rails.application.reload_routes!
  end

  def with_framework(framework)
    config = Rails.application.config.crudmatic
    before = config.css_framework
    config.css_framework = framework
    yield
  ensure
    config.css_framework = before
  end
end
