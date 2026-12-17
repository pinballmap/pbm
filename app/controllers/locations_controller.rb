class LocationsController < ApplicationController
  respond_to :html, only: %i[index]
  has_scope :by_location_name, :by_city_id, :by_at_least_n_machines, :by_at_least_n_machines_city, :by_at_least_n_machines_zone, :by_at_least_n_machines_type, :by_city_name, :by_city_no_state, :by_center_point_and_ne_boundary, :by_is_stern_army, :by_ic_active, :user_faved, :by_machine_name, :region, :by_machine_year_gte, :by_machine_year_lte, :by_payment_type
  has_scope :by_type_id, :by_location_id, :by_operator_id, :by_zone_id, :by_machine_id, :by_machine_single_id, :by_machine_group_id, :by_machine_id_ic, :by_machine_single_id_ic, :by_machine_year, :by_ipdb_id, :by_opdb_id, :manufacturer, :by_machine_type, :by_machine_display, :by_country, :by_state_name, :by_state_id, :by_all_ages, type: :array
  before_action :authenticate_user!, except: %i[index autocomplete autocomplete_city render_machines render_lmx_count_row render_last_updated render_location_detail render_recent_activity render_upcoming_events sanitize_integers random_machine]
  before_action :normalize_array_params
  rate_limit to: 100, within: 1.minute, only: :index, name: "locations_index"
  rate_limit to: 10, within: 5.seconds, only: :render_location_detail, name: "locations_render_location_detail"
  rate_limit to: 150, within: 10.minutes, only: :render_location_detail, name: "locations_render_location_detail_sustained"
  rate_limit to: 10, within: 5.seconds, only: :render_machines, name: "locations_render_machines"
  rate_limit to: 150, within: 10.minutes, only: :render_machines, name: "locations_render_machines_sustained"
  # Browsers only reach these through jQuery; a switch to fetch() must add X-Requested-With
  rate_limit to: 10, within: 10.minutes, only: %i[render_machines render_location_detail], if: -> { !request.xhr? && !bot? }, scope: "non_xhr", name: "non_xhr"

  def is_bot?
    browser.bot?
  end

  def autocomplete
    return render json: [] if params[:term].to_s.length < 3

    searchable_locations = @region&.locations || Location.all

    locations =
      searchable_locations
      .autocomplete_by_name(params[:term])
      .map do |l|
        {
          label: "#{l.name} (#{l.city}#{l.state.blank? ? '' : ', '}#{l.state})",
          value: l.name,
          id: l.id
        }
      end

    render json: locations
  end

  def autocomplete_city
    @searchable_cities =
      Location.matching_words(:city, params[:term])
              .sort_by(&:city)
              .map do |l|
                {
                  label: l.city_and_state,
                  value: l.city_and_state
                }
              end
    render json: @searchable_cities.uniq
  end

  def sanitize_integers
    array_params = %i[by_type_id by_location_id by_operator_id by_zone_id by_machine_id by_machine_single_id by_machine_group_id by_machine_id_ic by_machine_single_id_ic by_machine_year by_ipdb_id]
    scalar_params = %i[by_at_least_n_machines by_at_least_n_machines_city by_at_least_n_machines_type by_at_least_n_machines_zone by_machine_year_gte by_machine_year_lte]

    array_params.each do |p|
      next if params[p].blank?

      params[p] = Array(params[p]).map { |v| v.to_s.gsub(/[^0-9]/, "") }.reject(&:empty?)
    end

    scalar_params.each do |p|
      next if params[p].blank?

      params[p] = params[p].to_s.gsub(/[^0-9]/, "")
    end
  end

  def index
    @locations = []
    @locations_geojson = []
    @region = Region.find_by_name(params[:region])

    params.delete(:by_location_id) if !params[:by_location_name].blank? && !params[:by_location_id].blank?

    sanitize_integers

    @locations = apply_scopes(Location).select([ "id", "name", "lat", "lon", "machine_count" ]).uniq

    city_search = params[:by_city_name].present? || params[:by_city_no_state].present?

    # Same as MapsController#map_location_data, for /map links
    if @locations.blank? && city_search
      @address = params[:by_city_no_state].present? ? params[:by_city_no_state] : "#{params[:by_city_name]}, #{params[:by_state_name]}"
      geocode unless Rails.env.test?
      @visible_area_params = { nearby_lat: @nearby_lat, nearby_lon: @nearby_lon } if @region.blank? && @nearby_lat.present?
      nearby_locations
    else
      construct_geojson
      @visible_area_params = {} if @region.blank? && city_search
      map_location_load
    end

    respond_with(@locations) do |format|
      if @results_init == true
        format.html { render partial: "locations/locations", object: @locations }
      else
        format.html { render partial: "locations/render_locations", object: @locations }
      end
    end
  end

  def nearby_locations
    params.delete(:by_city_name)
    params.delete(:by_state_name)
    params.delete(:by_city_no_state)
    params.delete(:region)

    if @nearby_lat.present?
      find_nearby
      construct_geojson
    end

    nearby_locations_load
  end

  def find_nearby
    @near_distance = 15

    while @locations.blank? && @near_distance < 410
      @locations = apply_scopes(Location).near([ @nearby_lat, @nearby_lon ], @near_distance, select: "locations.name, locations.id, locations.lat, locations.lon, locations.machine_count")
      if @locations.empty?
        @near_distance *= 3
      end
    end
  end

  def nearby_locations_load
    @results_init = true
    @results_init = params[:results_init] if params[:results_init].present?

    if @locations_size == 0
      @locations = []
    elsif @locations_size == 1
      @pagy, @locations = pagy(apply_scopes(Location).near([ @nearby_lat, @nearby_lon ], @near_distance).includes(:location_type, :machines))
    else
      @pagy, @locations = pagy(apply_scopes(Location.near([ @nearby_lat, @nearby_lon ], @near_distance, select: "locations.id, locations.lat, locations.lon, locations.name, locations.location_type_id, locations.street, locations.city, locations.state, locations.zip, locations.country, locations.machine_count, locations.all_ages, locations.payment_type, locations.fave_count")).includes(:location_type, :machines), limit: 50)
    end
  end

  def map_location_load
    @results_init = true
    @results_init = params[:results_init] if params[:results_init].present?
    @sort = params[:sort]

    if @locations_size == 0
      @locations = []
    elsif @locations_size == 1
      @pagy, @locations = pagy(apply_scopes(Location).distinct.includes(:location_type, :machines))
    else
      columns = [ "id", "lat", "lon", "name", "location_type_id", "street", "city", "state", "zip", "country", "machine_count", "all_ages", "payment_type", "fave_count" ]
      columns << "region_id" if @region.present?
      @pagy, @locations = pagy(apply_scopes(Location).select(columns).distinct.order(sort_order).includes(:location_type, :machines), limit: 50)
    end
  end

  def construct_geojson
    @locations_size = @locations.size
    @machines_sum = @locations.sum(&:machine_count)

    @locations_geojson = @locations.sort { |a, b| a.machine_count - b.machine_count }.map.with_index do |location, index|
      {
        type: "Feature",
        id: location.id,
        properties: {
          machine_count: location.machine_count,
          id: location.id,
          name: location.name.gsub(/'|"/, "’"),
          order: index
        },
        geometry: {
          type: "Point",
          coordinates: [ location.lon.to_f, location.lat.to_f ]
        }
      }
    end.to_json
  end

  def geocode
    results = Geocoder.search(@address, lookup: :here)
    results = Geocoder.search(@address) if results.blank?
    if results.present?
      @nearby_lat, @nearby_lon = results.first.coordinates
    end
  end

  def render_machines
    machines = LocationMachineXref.where(location_id: params[:id]).includes(:machine)
    logged_in = current_user ? "logged_in" : "logged_out"
    life_list_machine_ids = current_user ? UserMachineXref.where(user_id: current_user.id, machine_id: machines.map(&:machine_id)).pluck(:machine_id).to_set : Set.new
    sort = Machine::SORT_OPTIONS.include?(params[:sort]) ? params[:sort] : "alphabetical"
    machines = machines.sort_by { |lmx| Machine.sort_key(lmx.machine, sort, life_list_machine_ids) }

    machine_page_ids = helpers.machine_page_canonical_ids(machines.map(&:machine))

    render partial: "locations/render_machines", locals: { location_machine_xrefs: machines, logged_in: logged_in, life_list_machine_ids: life_list_machine_ids, machine_page_ids: machine_page_ids }
  end

  def render_lmx_count_row
    render partial: "locations/lmx_count_row", locals: { location: Location.find(params[:id]) }
  end

  def render_update_metadata
    render partial: "locations/render_update_metadata", locals: { l: Location.find(params[:id]) }
  end

  def render_metadata_edit_form
    render partial: "locations/metadata_edit_form", locals: { l: Location.find(params[:id]) }
  end

  def render_last_updated
    render partial: "locations/render_last_updated", locals: { l: Location.find(params[:id]) }
  end

  def render_add_machine
    render partial: "locations/render_add_machine", locals: { l: Location.find(params[:id]) }
  end

  def render_location_detail
    @record_not_found = false
    l = Location.find_by_id(params[:id]) or not_found

    if @record_not_found == true
      render file: Rails.public_path.join("404.html"), status: :not_found, layout: false
    else
      render partial: "locations/render_location_detail", locals: { l: l }
    end
  end

  def render_recent_activity
    @record_not_found = false
    l = Location.find_by_id(params[:id]) or not_found

    if @record_not_found == true
      render file: Rails.public_path.join("404.html"), status: :not_found, layout: false
    else
      user = current_user
      requested_types = params[:submission_type].blank? ? UserSubmission::ACTIVITY_SUBMISSION_TYPES + [ "new_msx" ] : Array(params[:submission_type])
      scope = UserSubmission.activity_scope(requested_types, user)

      user_submissions = scope.where.not(submission: nil).order("created_at DESC").at_location(l).includes([ :user, :location ])
      @pagy, @recent_activity = pagy(user_submissions)
      render partial: "locations/render_recent_activity", locals: { l: l, pagy: @pagy }
    end
  end

  def render_upcoming_events
    l = Location.find_by_id(params[:id])
    return render file: Rails.public_path.join("404.html"), status: :not_found, layout: false unless l

    render partial: "locations/render_upcoming_events", locals: { events: l.events.upcoming }
  end

  def random_machine
    l = Location.find(params[:id])
    machine = l.machines.order(Arel.sql("RANDOM()")).limit(1).pick(:name, :year, :manufacturer)
    render json: { name: machine ? Machine.new(name: machine[0], year: machine[1], manufacturer: machine[2]).name_and_year : nil }
  end

  def not_found
    @record_not_found = true
  end

  def update_metadata
    l = Location.find(params[:id])

    values, message_type = l.update_metadata(
      current_user.nil? ? nil : current_user,
      phone: params[:new_phone],
      website: params[:new_website],
      operator_id: params[:new_operator],
      location_type_id: params[:new_location_type],
      all_ages: params[:new_all_ages],
      payment_type: params[:new_payment_type],
      description: params[:new_desc]
    )

    if message_type == "errors"
      render json: { error: values.uniq.join("<br />") }
    else
      head :ok
    end
  end

  def confirm
    l = Location.find(params[:id])
    l.confirm(current_user || nil)
    l
  end

  private

  def sort_order
    params[:sort] == "machine_count" ? "locations.machine_count DESC, locations.name" : "locations.name"
  end
end
