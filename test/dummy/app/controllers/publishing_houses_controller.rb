class PublishingHousesController < ApplicationController
  include CrudmaticControllerMethods

  crudmatic_controller_for PublishingHouse
  crudmatic_actions [:index, :show, :create, :update, :destroy]
end
