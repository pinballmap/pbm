class MapsController < ApplicationController
  # not_in_life_list is left out: alone it matches most of the world, so the map opens nearby instead
  MAP_FILTER_PARAMS = %i[
    address by_machine_id by_machine_single_id by_machine_group_id by_machine_name by_location_name by_location_id
    user_faved by_city_name by_city_id by_state_name by_city_no_state by_country by_at_least_n_machines
    by_at_least_n_machines_type by_type_id by_ic_active by_is_stern_army by_machine_type by_machine_display
    manufacturer by_operator_id by_operator_name by_machine_id_ic by_machine_single_id_ic by_machine_year_gte
    by_machine_year_lte by_opdb_id by_ipdb_id by_all_ages by_payment_type
  ].freeze

  before_action :normalize_array_params
  before_action :normalize_machine_lookup_params
  has_scope :by_location_name, :by_at_least_n_machines, :user_faved, :by_city_name, :by_city_no_state, :by_ic_active, :by_machine_year_gte, :by_machine_year_lte, :by_payment_type, :by_machine_name, :by_is_stern_army
  has_scope :by_type_id, :by_location_id, :by_machine_id, :by_operator_id, :by_machine_single_id, :by_machine_type, :by_machine_display, :manufacturer, :by_country, :by_state_name, :by_machine_id_ic, :by_machine_single_id_ic, :by_all_ages, :by_machine_year, type: :array
  has_scope(:not_in_life_list) { |controller, scope| controller.send(:life_list_filter_active?) ? scope.not_in_life_list(controller.current_user.id) : scope }

  rate_limit to: 100, within: 5.minutes, only: :region, name: "maps_region"
  rate_limit to: 80, within: 1.minute, only: %i[region map operators_autocomplete map_location_data], name: "maps_general"
  # Tripping this triggers the escalating ban, and results reload on every pan
  rate_limit to: 200, within: 1.minute, only: %i[region_location_load map_location_load get_bounds_load nearby_locations_load get_bounds region_init_load], name: "maps_post_load"
  # Browsers only reach these through jQuery; a switch to fetch() must add X-Requested-With
  rate_limit to: 10, within: 10.minutes, only: %i[region_location_load map_location_load get_bounds_load nearby_locations_load get_bounds region_init_load map_location_data], if: -> { !request.xhr? && !bot? }, scope: "non_xhr", name: "non_xhr"

  def map
    if !params[:by_location_id].blank? && (loc = Location.includes(:machines, :location_type, :last_updated_by_user, location_machine_xrefs: :machine).where(id: params[:by_location_id]).first)
      @summary_location = loc if Array(params[:by_location_id]).size == 1
      @title_params[:title] = "#{loc.name} - Pinball Map"
      @canonical_url = map_url(by_location_id: loc.id, protocol: "https")
      machine_length = " - " + loc.machine_count.to_s + " " + "machine".pluralize(loc.machine_count) unless loc.machine_count.zero?
      machine_list = " - " + loc.machine_names_first_no_year.join(", ") unless loc.machine_names_first_no_year.empty?
      @title_params[:title_meta] = "#{loc.name} on Pinball Map! " + loc.full_street_address + machine_length.to_s + machine_list.to_s
    elsif (target = helpers.machine_summary_target(params))
      machine, version_only = target
      @summary_machine = machine
      @summary_version_only = version_only
      group = machine.all_machines_in_machine_group.sort_by(&:id)
      @og_image = ((version_only ? [ machine ] : []) + group).find { |m| m.opdb_img.present? }&.opdb_img
      @title_params[:title] = helpers.machine_page_title(machine, version_only:)
      @title_params[:title_meta] = helpers.machine_page_description(machine, version_only:)
      @canonical_url = version_only ? map_url(by_machine_single_id: machine.id, protocol: "https") : map_url(by_machine_id: group.first.id, protocol: "https")
    end

    selected_machine_ids = (Array(params[:by_machine_id]) + Array(params[:by_machine_single_id]) + Array(params[:by_machine_id_ic]) + Array(params[:by_machine_single_id_ic])).map(&:to_i).uniq
    @selected_machines = Machine.where(id: selected_machine_ids)

    @faved_location_ids = current_user ? UserFaveLocation.where(user_id: current_user.id).pluck(:location_id) : []

    @url_only_filters = {
      by_is_stern_army: params[:by_is_stern_army].presence,
      by_machine_year: Array(params[:by_machine_year]).compact_blank.presence
    }.compact

    @map_no_params = MAP_FILTER_PARAMS.all? { |key| params[key].blank? }

    @nearby_lat = 39.5718
    @nearby_lon = -99.1066
    if is_bot?
      @map_init_zoom = 18
    else
      @map_init_zoom = 4
    end

    if ENV["GEO_BUCKET"] && !is_bot?
      geocode_ip
      if !@nearby_lat.nil?
        @map_init_zoom = 6
        @ip_located = true
      end
    end
  end

  def geocode_ip
    @nearby_lat, @nearby_lon = ""

    if Rails.env.production? || Rails.env.staging?
      @nearby_lat, @nearby_lon = Geocoder.search("#{request.remote_ip}").first.coordinates
    elsif Rails.env.development?
      @nearby_lat, @nearby_lon = Geocoder.search("174.203.131.43").first.coordinates # random IP instead of localhost
    elsif Rails.env.test?
      # hardcode a PDX lat/lon during tests
      @nearby_lat = 45.5905
      @nearby_lon = -122.7549
    end
  end

  def find_nearby
    while @locations.blank? && @near_distance < 410
      @locations = apply_scopes(Location).near([ @nearby_lat, @nearby_lon ], @near_distance, select: "locations.name, locations.id, locations.lat, locations.lon, locations.machine_count")
      if @locations.empty?
        @near_distance *= 3
      end
    end
  end

  def nearby_locations
    @results_init = true
    @locations_size = 0
    @machines_sum = 0
    @locations_geojson = []

    if @nearby_lat.present?
      find_nearby
      construct_geojson
    end

    nearby_locations_load
  end

  def nearby_locations_load
    @results_init = params[:results_init] if params[:results_init].present?
    @sorted_by_distance = true
    boundsData = nil

    if @locations_size == 0 && @results_init == true
      @locations = []
    elsif @locations_size == 1 && @results_init == true
      @pagy, @locations = pagy(apply_scopes(Location).near([ @nearby_lat, @nearby_lon ], @near_distance).includes(:location_type, :machines))
    else
      # No path: option; this action needs map_location_data's geocoding
      @pagy, @locations = pagy(apply_scopes(Location.near([ @nearby_lat, @nearby_lon ], @near_distance, select: "locations.id, locations.lat, locations.lon, locations.name, locations.location_type_id, locations.street, locations.city, locations.state, locations.zip, locations.country, locations.machine_count, locations.all_ages, locations.payment_type, locations.fave_count")).includes(:location_type, :machines), limit: 50)
    end

    if @results_init == true
      render partial: "locations/locations", layout: false
    else
      render partial: "locations/render_locations", object: @locations
    end
  end

  def region_init_load
    @results_init = true
    @region_id = params[:region_id]
    @locations = []
    @locations_size = 0
    @machines_sum = 0

    @locations = apply_scopes(Location).where(region_id: @region_id).select([ "name", "id", "lat", "lon", "machine_count" ])

    construct_geojson

    region_location_load
  end

  def region_location_load
    @results_init = params[:results_init] if params[:results_init].present?
    @sort = params[:sort]
    boundsData = nil
    @region_id = params[:region_id]
    @region = Region.find_by_id(params[:region_id])

    if @locations_size == 0 && @results_init == true
      @locations = []
    elsif @locations_size == 1 && @results_init == true
      @pagy, @locations = pagy(apply_scopes(Location).where([ "region_id = ?", @region_id ]).includes(:location_type, :machines))
    else
      @pagy, @locations = pagy(apply_scopes(Location).where([ "region_id = ?", @region_id ]).where(city_condition).where(zone_condition).select(Location::LIST_COLUMNS).order(sort_order).includes(:location_type, :machines), limit: 50, path: "/region_location_load")
    end

    if @results_init == true
      render partial: "locations/locations", layout: false
    else
      render partial: "locations/render_locations", object: @locations
    end
  end

  def get_bounds
    @results_init = true
    @viewport_results = true
    @bounds = [ params[:boundsData][:sw][:lat], params[:boundsData][:sw][:lng], params[:boundsData][:ne][:lat], params[:boundsData][:ne][:lng] ]
    scope = apply_scopes(Location).within_bounding_box(@bounds)
    json = {}

    if params[:markers] != "0"
      @locations = scope.select([ "name", "id", "lat", "lon", "machine_count" ])
      construct_geojson
      json[:features] = @geojson_features
    end

    if params[:list] != "0"
      if @locations_size.nil?
        @locations_size = scope.count
        @machines_sum = scope.sum(:machine_count)
      end
      load_bounds_list
      json[:html] = render_to_string(partial: "locations/locations", formats: [ :html ], layout: false)
    end

    render json: json
  end

  def get_bounds_load
    @results_init = params[:results_init] if params[:results_init].present?
    load_bounds_list

    if @results_init == true
      render partial: "locations/locations", layout: false
    else
      render partial: "locations/render_locations", object: @locations
    end
  end

  def construct_geojson
    @locations_size = @locations.size
    @machines_sum = @locations.sum(&:machine_count)

    @geojson_features = @locations.sort { |a, b| a.machine_count - b.machine_count }.map.with_index do |location, index|
      {
        type: "Feature",
        id: location.id,
        properties: {
          machine_count: location.machine_count,
          id: location.id,
          name: location.name.gsub(/'|"/, "\u2019"),
          order: index
        },
        geometry: {
          type: "Point",
          coordinates: [ location.lon.to_f, location.lat.to_f ]
        }
      }
    end
    @locations_geojson = @geojson_features.to_json
  end

  def map_location_data
    @locations = []
    @locations_size = 0
    @machines_sum = 0
    @results_init = true

    params.delete(:by_machine_name) unless params[:by_machine_id].blank? && params[:by_machine_single_id].blank?

    @nearby_lat, @nearby_lon = ""
    if params[:address].blank? || !params[:by_city_name].blank? || !params[:by_city_no_state].blank? || !params[:by_location_id].blank?
      @locations = apply_scopes(Location).select([ "name", "id", "lat", "lon", "machine_count" ]).uniq
      if @locations.blank? && !params[:by_city_name].blank?
        params.delete(:by_city_name)
        params.delete(:by_state_name)
        params.delete(:by_city_no_state)
      end
    end
    if @locations.blank? && params[:address].present? &&
        params[:by_location_id].blank? &&
        params[:by_city_name].blank? &&
        params[:by_city_no_state].blank?
      fuzzy = apply_scopes(Location.by_location_name(params[:address])).select([ "name", "id", "lat", "lon", "machine_count" ])
      if fuzzy.any?
        @locations = fuzzy
        @fuzzy_location_ids = fuzzy.map(&:id)
      end
    end

    # City and geocoded address searches frame their matches, then the client
    # loads everything in view (with @visible_area_params)
    if @locations.blank?
      geocode unless params[:address].blank?
      @near_distance = 15
      @visible_area_params = { nearby_lat: @nearby_lat, nearby_lon: @nearby_lon } if @nearby_lat.present?
      nearby_locations
    else
      construct_geojson

      @visible_area_params = {} if params[:by_city_name].present? || params[:by_city_no_state].present?
      map_location_load
    end
  end

  def map_location_load
    @results_init = params[:results_init] if params[:results_init].present?
    @sort = params[:sort]
    boundsData = nil
    base_scope = @fuzzy_location_ids ? Location.where(id: @fuzzy_location_ids) : apply_scopes(Location)
    if @locations_size == 0 && @results_init == true
      @locations = []
    elsif @locations_size == 1 && @results_init == true
      @pagy, @locations = pagy(base_scope.distinct.includes(:location_type, :machines))
    else
      # No path: option; this action needs map_location_data's fuzzy matches
      @pagy, @locations = pagy(base_scope.select(Location::LIST_COLUMNS).distinct.order(sort_order).includes(:location_type, :machines), limit: 50)
    end

    if @results_init == true
      render partial: "locations/locations", layout: false, object: @locations
    else
      render partial: "locations/render_locations", object: @locations
    end
  end

  def operator_location_data
    @results_init = true
    @locations_size = 0
    @machines_sum = 0
    @locations = Location.where(operator_id: params[:by_operator_id]).select([ "name", "id", "lat", "lon", "machine_count" ])

    construct_geojson

    operator_location_load
  end

  def operator_location_load
    @results_init = params[:results_init] if params[:results_init].present?
    @sort = params[:sort]
    boundsData = nil

    if @locations_size == 0 && @results_init == true
      @locations = []
    elsif @locations_size == 1 && @results_init == true
      @pagy, @locations = pagy(Location.where(operator_id: params[:by_operator_id]).includes(:location_type, :machines))
    else
      @pagy, @locations = pagy(Location.where(operator_id: params[:by_operator_id]).select(Location::LIST_COLUMNS).order(sort_order).includes(:location_type, :machines).limit(100))
    end

    if @results_init == true
      render partial: "locations/locations", layout: false, object: @locations
    else
      render partial: "locations/render_locations", object: @locations
    end
  end

  # Cached so repeats (page turns, re-sorts) don't count toward the rate limit
  def geocode
    key = "maps:geocode:#{params[:address].to_s.downcase.squish}"
    @nearby_lat, @nearby_lon = Rails.cache.fetch(key, expires_in: 30.days, skip_nil: true) do
      next nil if geocode_rate_limited?

      if Rails.env.test?
        results = Geocoder.search(params[:address], lookup: :test)
      else
        results = Geocoder.search(params[:address], lookup: :here)
        results = Geocoder.search(params[:address]) if results.blank?
      end
      [ results.first.latitude, results.first.longitude ] if results.present?
    end
  end

  def geocode_rate_limited?
    count = Rails.cache.increment("rate-limit:maps:geocode:#{request.remote_ip}", 1, expires_in: 4.minutes)
    count && count > 20
  end

  def region
    @locations = Location.where("region_id = ?", @region.id).includes(:location_type, :operator)
    @location_count = @locations.count
    @lmx_count = @region.machines_count

    if !params[:by_location_id].blank? && (loc = Location.includes(:machines).where(id: params[:by_location_id]).first)
      @title_params[:title] = "#{loc.name} - #{@region.full_name} Pinball Map"
      @canonical_url = map_url(by_location_id: loc.id, protocol: "https")
      machine_length = " - " + loc.machine_count.to_s + " " + "machine".pluralize(loc.machine_count) unless loc.machine_count.zero?
      machine_list = " - " + loc.machine_names_first_no_year.join(", ") unless loc.machine_names_first_no_year.empty?
      @title_params[:title_meta] = "#{loc.name} on Pinball Map! " + loc.full_street_address + machine_length.to_s + machine_list.to_s
    end

    @region_fullname = @region.present? ? "the #{@region.full_name}" : ""

    cities = {}
    location_types = {}
    operators = {}

    @locations.each do |l|
      location_types[l.location_type_id] = l if l.location_type_id

      cities[l.city] = l

      operators[l.operator_id] = l if l.operator_id

      @region_no_params = params[:address].blank? && params[:by_machine_id].blank? && params[:by_machine_single_id].blank? && params[:by_machine_group_id].blank? && params[:by_machine_name].blank? && params[:by_location_name].blank? && params[:by_location_id].blank? && params[:user_faved].blank? && params[:by_city_name].blank? && params[:by_city_id].blank? && params[:by_state_name].blank? && params[:by_city_no_state].blank? && params[:by_country].blank? && params[:by_at_least_n_machines].blank? && params[:by_at_least_n_machines_city].blank? && params[:by_at_least_n_machines_type].blank? && params[:by_at_least_n_machines_zone].blank? && params[:by_type_id].blank? && params[:by_ic_active].blank? && params[:by_is_stern_army].blank? && params[:by_machine_type].blank? && params[:by_machine_display].blank? && params[:manufacturer].blank? && params[:by_operator_id].blank? && params[:by_operator_name].blank? && params[:by_machine_year_gte].blank? && params[:by_machine_year_lte].blank?
    end

    @search_options = {
      "type" => {
        "id"   => "id",
        "name" => "name",
        "search_collection" => location_types.values.map(&:location_type).sort_by(&:name)
      },
      "location" => {
        "id"   => "id",
        "name" => "name_and_city",
        "search_collection" => @locations.sort_by(&:massaged_name),
        "autocomplete" => 1
      },
      "machine" => {
        "id"   => "id",
        "name" => "name_and_year",
        "search_collection" => @region.machines.sort_by(&:picker_sort_key),
        "autocomplete" => 1
      },
      "zone" => {
        "id"   => "id",
        "name" => "name",
        "search_collection" => Zone.where("region_id = ?", @region.id).order("name")
      },
      "operator" => {
        "id"   => "id",
        "name" => "name",
        "search_collection" => operators.values.map(&:operator).sort_by(&:name)
      },
      "city" => {
        "id"   => "city",
        "name" => "city",
        "search_collection" => cities.values.sort_by(&:city)
      }
    }

    render "#{@region.name}/region" if lookup_context.find_all("#{@region.name}/region").any?
  end

  def operators_autocomplete
    list = Rails.cache.fetch("operators_autocomplete_list", expires_in: 1.hour) do
      Operator.order(:name).pluck(:id, :name)
    end
    render json: list.map { |id, name| { id: id.to_s, text: name } }
  end

  private

  def load_bounds_list
    @sort = params[:sort]
    @nearby_lat = params[:nearby_lat].presence
    @nearby_lon = params[:nearby_lon].presence
    # An IP position can be off by tens of miles: fine for ordering, misleading as a distance
    @hide_distance = params[:nearby_source] == "ip"
    @bounds = [ params[:boundsData][:sw][:lat], params[:boundsData][:sw][:lng], params[:boundsData][:ne][:lat], params[:boundsData][:ne][:lng] ]
    set_near_origin
    # Distances from the user next to a map-center ordering would look out of order
    @hide_distance ||= @sort == "near" && @near_basis == "map"

    if @locations_size == 0 && @results_init == true
      @locations = []
    elsif @locations_size == 1 && @results_init == true
      @pagy, @locations = pagy(apply_scopes(Location).within_bounding_box(@bounds).includes(:location_type, :machines))
    else
      @pagy, @locations = pagy(apply_scopes(Location).within_bounding_box(@bounds).select(Location::LIST_COLUMNS).order(sort_order).includes(:location_type, :machines), limit: 50, path: "/get_bounds_load")
    end
  end

  # A user position off the map means they're browsing elsewhere
  def set_near_origin
    sw_lat, sw_lng, ne_lat, ne_lng = @bounds.map(&:to_f)
    crosses_antimeridian = sw_lng > ne_lng
    @near_sortable = true

    if @nearby_lat.present? && @nearby_lon.present?
      lat = @nearby_lat.to_f
      lon = @nearby_lon.to_f
      lon_inside = crosses_antimeridian ? (lon >= sw_lng || lon <= ne_lng) : lon.between?(sw_lng, ne_lng)
      if lat.between?(sw_lat, ne_lat) && lon_inside
        @near_origin = [ lat, lon ]
        @near_basis = params[:nearby_source] == "ip" ? "ip" : "device"
        return
      end
    end

    center_lng = crosses_antimeridian ? (sw_lng + ne_lng + 360) / 2 : (sw_lng + ne_lng) / 2
    center_lng -= 360 if center_lng > 180
    @near_origin = [ (sw_lat + ne_lat) / 2, center_lng ]
    @near_basis = "map"
  end

  def sort_order
    if @sort == "near" && @near_origin
      Arel.sql("#{Location.distance_from_sql(@near_origin)}, locations.name")
    else
      Location.list_order(@sort)
    end
  end

  def city_condition
    [ "city = ?", params[:by_city_id] ] unless params[:by_city_id].blank?
  end

  def zone_condition
    [ "zone_id = ?", params[:by_zone_id] ] unless params[:by_zone_id].blank?
  end

  # The map's machine picker (and the pan-and-refresh flow, which rebuilds its filter params
  # from that widget's current selection) only knows about by_machine_id/by_machine_single_id.
  # by_opdb_id/by_ipdb_id/by_machine_group_id have no widget representation, so without this,
  # panning the map after loading a URL with one of those params silently drops the filter.
  # Folding them into by_machine_id/by_machine_single_id here makes them ride the same,
  # already-widget-aware path as a normal machine selection.
  def normalize_machine_lookup_params
    opdb_ids = Array(params[:by_opdb_id]).reject(&:blank?)
    ipdb_ids = Array(params[:by_ipdb_id]).reject(&:blank?)
    group_ids = Array(params[:by_machine_group_id]).reject(&:blank?)

    return if opdb_ids.empty? && ipdb_ids.empty? && group_ids.empty?

    single_ids = Array(params[:by_machine_single_id]).reject(&:blank?)
    single_ids += Machine.where(opdb_id: opdb_ids).pluck(:id).map(&:to_s) if opdb_ids.any?
    single_ids += Machine.where(ipdb_id: ipdb_ids.map(&:to_i)).pluck(:id).map(&:to_s) if ipdb_ids.any?
    params[:by_machine_single_id] = single_ids.uniq if single_ids.any?

    if group_ids.any?
      group_machine_ids = Array(params[:by_machine_id]).reject(&:blank?)
      group_ids.each do |group_id|
        representative_id = Machine.where(machine_group_id: group_id.to_i).pick(:id)
        group_machine_ids << representative_id.to_s if representative_id
      end
      params[:by_machine_id] = group_machine_ids.uniq if group_machine_ids.any?
    end

    params.delete(:by_opdb_id)
    params.delete(:by_ipdb_id)
    params.delete(:by_machine_group_id)
  end
end
