module CrudmaticControllerMethods
  extend ActiveSupport::Concern

  included do
    rescue_from ActiveRecord::RecordNotFound, with: :record_not_found
    helper Crudmatic::ExtendableHelper
    include CrudmaticHelper
    
    before_action :set_record, only: [:show, :edit, :update, :destroy]

    class_attribute :_crudmatic_model_class
    class_attribute :_crudmatic_actions
    class_attribute :_crudmatic_search_attributes
    
    # Set defaults
    self._crudmatic_actions = [:index, :show, :create, :update, :destroy, :bulk_edit]
  end

  class_methods do
    def crudmatic_controller_for(model_class)
      self._crudmatic_model_class = model_class
    end

    def crudmatic_actions(actions_array)
      self._crudmatic_actions = actions_array
    end

    def crudmatic_search_attributes(attrs_array)
      self._crudmatic_search_attributes = attrs_array
    end
  end

  # GET
  def index
    @records = records_scope
    
    # Apply ordering using the new config system
    @records = @records.order(index_order)

    @records = apply_search_params(@records)
    @records = apply_filter_params(@records)
    
    # Apply pagination using offset
    @total_count     = @records.count
    @offset          = params[:offset].to_i
    @limit           = pagination_limit
    @records         = @records.offset(@offset).limit(@limit)
    
    # Calculate pagination info
    @current_page    = (@offset / @limit) + 1
    @total_pages     = (@total_count.to_f / @limit).ceil
    @has_previous    = @offset > 0
    @has_next        = @offset + @limit < @total_count
    @previous_offset = [@offset - @limit, 0].max
    @next_offset     = @offset + @limit
    
    # Set attributes for views
    @attributes = model_class.respond_to?(:index_attributes) ? model_class.index_attributes : []
    
    render_with_engine_fallback
  end

  def show
    unless crud_actions.include?(:show)
      raise ActionController::RoutingError.new("Show action not allowed")
    end
    render_with_engine_fallback
  end

  def new
    unless crud_actions.include?(:create)
      raise ActionController::RoutingError.new("New record action not allowed")
    end

    @record = model_class.new
    render_with_engine_fallback
  end

  def edit
    unless crud_actions.include?(:update)
      raise ActionController::RoutingError.new("Edit action not allowed")
    end
    render_with_engine_fallback
  end

  # POST
  def create
    unless crud_actions.include?(:create)
      raise ActionController::RoutingError.new("Create action not allowed")
    end

    # allow setting @record, then calling super to complete the request
    if @record.nil?
      @record = model_class.new(record_params)
    end

    if @record.save
      respond_to do |format|
        format.html { redirect_to view_path(@record), notice: "#{crud_title_for(model_class)} was successfully created." }
        format.json { render :show }
      end
    else
      respond_to do |format|
        format.html { render_with_engine_fallback('new') }
        format.json { render json: { errors: @record.errors.full_messages } }
      end
    end
  end

  # PATCH/PUT
  def update
    unless crud_actions.include?(:update)
      raise ActionController::RoutingError.new("Update action not allowed")
    end

    if @record.update(record_params)
      respond_to do |format|
        format.html { redirect_to view_path(@record), notice: "#{crud_title_for(model_class)} was successfully updated." }
        format.json { render :show }
      end
    else
      respond_to do |format|
        format.html { render_with_engine_fallback('edit') }
        format.json { render json: { errors: @record.errors.full_messages } }
      end
    end
  end

  # DELETE 
  def destroy
    unless crud_actions.include?(:destroy)
      raise ActionController::RoutingError.new("Destroy action not allowed")
    end

    @record.destroy
    redirect_to index_path(model_class), notice: "#{crud_title_for(model_class)} was successfully destroyed."
  end

  # PATCH /items/bulk
  def bulk
    unless crud_actions.include?(:update)
      raise ActionController::RoutingError.new("Bulk update action not allowed")
    end

    ids = params[:id]
    if ids.is_a?(String)
      ids = ids.split(',')
    end
    
    @records = records_scope.where(id: ids)

    ActiveRecord::Base.transaction do
      if @records.all? { |r| r.update(bulk_record_params) }
        respond_to do |format|
          format.html { redirect_back(fallback_location: index_path(model_class), notice: "#{@records.size} #{crud_title_for(model_class)} was successfully updated.") }
          format.json { render :index }
        end
      else
        error_messages = @records.map { |r| r.errors.full_messages }.flatten.uniq
        respond_to do |format|
          format.html do
            flash[:error] = "Failed to save: #{error_messages.join('; ')}"
            redirect_back(fallback_location: index_path(model_class))
          end
          
          format.json { render json: { errors: error_messages } }
        end
        raise ActiveRecord::Rollback.new("Validation failed")
      end
    end
  end
  
  def to_s
    self.class.to_s.sub(/Controller$/, '').underscore.gsub('_', ' ').titleize
  end

  def model_class
    from_var = self.class._crudmatic_model_class

    if from_var.nil?
      klass_name = self.class.to_s.sub(/Controller$/, '').singularize
      begin
        klass_name.constantize
      rescue NameError
        raise NameError.new("Cannot find model for controller #{self.class}. Assumed to be #{klass_name.inspect}. Set with crudmatic_controller_for ModelName in the controller.")
      end
    else
      from_var
    end
  end

  def crud_actions
    self.class._crudmatic_actions || [:index, :show, :create, :update, :destroy]
  end
  
  def pagination_limit
    if model_class.respond_to?(:crudmatic_config)
      model_class.crudmatic_config.pagination_limit
    else
      50 # default fallback
    end
  end
  
  def index_order
    # Use crudmatic config or fallback
    if model_class.respond_to?(:crudmatic_config)
      model_class.crudmatic_config.index_order
    else
      { id: :desc } # default fallback
    end
  end
  
  protected

  # Try host app's controller's views first.
  # If no override exists, then fall back to framework-specific engine template
  def render_with_engine_fallback(action = action_name)
    framework = Rails.application.config.crudmatic&.css_framework || :bootstrap

    # 1. First, try host app view in its usual location, IE, app/view/books/index.html.erb
    if lookup_context.exists?("#{controller_path}/#{action}", [], true)
      render "#{controller_path}/#{action}"

    # 2. Framework-specific engine template, when there is one in this format.
    elsif lookup_context.exists?("crudmatic/#{framework}/#{action}", [], false)
      render template: "crudmatic/#{framework}/#{action}"

    # 3. Otherwise the framework-agnostic one, which is how JSON is served:
    # the framework directories hold the HTML views, and crudmatic/index.json
    # and crudmatic/show.json sit beside them, the same whichever CSS
    # framework is configured.
    else
      render template: "crudmatic/#{action}"
    end
  end
  
  def apply_search_params(scope)
    if params[:q] && model_class.respond_to?(:search_attributes)
      t = model_class.arel_table
      conds = nil
      model_class.search_attributes.each do |a|
        q = params[:q].to_s.strip
        next if q.blank?
        c = t[a].matches("%#{q}%")
        if conds.nil?
          conds = c
        else
          conds = conds.or(c)
        end
      end
      scope = scope.where(conds)
    elsif params[:q]
      flash[:error] = 'Search is not supported.'
    end
    scope
  end

  def apply_filter_params(scope)
    return scope unless model_class.respond_to?(:filter_attributes)
    
    model_class.filter_attributes.each do |filter_attr|
      param_value = params[filter_attr.to_sym]
      next if param_value.blank?
      
      # Only apply filter if this attribute is actually filterable
      if model_class.filter_attributes.include?(filter_attr.to_sym) || 
         model_class.filter_attributes.include?(filter_attr.to_s)
        scope = scope.where(filter_attr => param_value)
      end
    end
    
    scope
  end

  # Override if need to provide specific permissions or limiting scopes
  def records_scope
    model_class
  end

  # Use callbacks to share common setup or constraints between actions.
  def set_record
    public_id_field = model_class.crudmatic_config.public_id
    if public_id_field
      @record = records_scope.find_by!(public_id_field => params[:id])
    else
      @record = records_scope.find(params[:id])
    end
  end

  # Only allow a trusted parameter "safe list" through.
  def record_params
    tmp_record   = model_class.new # used to get input type
    klass_sym    = model_class.model_name.param_key.to_sym
    simple_attrs = model_class.permitted_attributes

    array_attrs = []
    # this is for a javascript array, needs updating
    # array_attrs  = model_class.permitted_attributes.map do |a|
    #   a = a.to_s.gsub(/[^a-zA-Z0-9_]/, '') # scrub
    #   if tmp_record.respond_to?("#{a}_input_type") && tmp_record.send("#{a}_input_type") == :checkbox_multi
    #     [a, []]
    #   else
    #     nil
    #   end
    # end.compact.to_h
    
    # Replicate this syntax .permit(:name, :description, friends: [])
    if array_attrs.any?
      out = params.require(klass_sym).permit(*simple_attrs, **array_attrs)
    else
      out = params.require(klass_sym).permit(*simple_attrs)
    end
    out
  end

  # same as record params, but removes where param value is is nil
  def bulk_record_params
    klass_sym = model_class.model_name.param_key.to_sym
    attrs = model_class.permitted_attributes.reduce([]) do |acc, a|
      # NOTE, this does not support bulk updates to nested attributes for associated models
      if a.is_a?(Symbol) && params[klass_sym]
        if params[klass_sym][a].present?
          acc << a
        elsif a.to_s =~ /_id$/ # handle if :belongs_to_id is the attr but :belongs_to is the param
          aa = a.to_s.sub(/_id$/, '').to_sym
          acc << aa if params[klass_sym][aa].present?
        end
      end
      acc
    end
    params.require(klass_sym).permit(*attrs)
  end

  def record_not_found(error)
    if params[:format] == "json"
      msg = "Cannot find #{model_class.name} with ID #{params[:id].inspect}"
      render json: { error: msg }, status: :not_found
    else
      raise error
    end
  end
end
