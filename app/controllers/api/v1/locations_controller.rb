module Api
  module V1
    class LocationsController < BaseController
      include ActionView::Helpers::NumberHelper
      include Pagy::Method
      skip_before_action :verify_authenticity_token
      skip_before_action :require_api_token, only: %i[top_cities top_cities_by_machine type_count countries top_locations most_saved]

      before_action :allow_cors
      before_action :normalize_array_params

      has_scope :by_location_name, :by_machine_name, :by_city_id, :by_city_no_state, :by_at_least_n_machines, :by_at_least_n_machines_city, :by_at_least_n_machines_zone, :by_at_least_n_machines_type, :region, :by_is_stern_army, :regionless_only, :by_ic_active, :by_machine_year_gte, :by_machine_year_lte, :by_payment_type
      has_scope :by_type_id, :by_location_id, :by_machine_id, :by_zone_id, :by_operator_id, :by_machine_single_id, :by_machine_group_id, :by_ipdb_id, :by_opdb_id, :manufacturer, :by_machine_type, :by_machine_display, :by_machine_id_ic, :by_machine_single_id_ic, :by_machine_year, :by_country, :by_state_name, :by_state_id, :by_all_ages, type: :array
      has_scope :not_in_life_list, only: :within_bounding_box
      rate_limit to: 30, within: 10.minutes, by: :api_token_rate_limit_key, only: [ :suggest, :update ], name: "api_locations_suggest_update"
      # All app installs share one api token, so throttle geocoding per IP to protect the HERE quota.
      rate_limit to: 20, within: 1.minute, by: -> { request.remote_ip }, only: :geocode_lat_lon, name: "api_locations_geocode"

      MAX_MILES_TO_SEARCH_FOR_CLOSEST_LOCATION = 50
      MAX_BBOX_DIAGONAL_MILES_FOR_UNLIMITED_RESULTS = 500
      FORCED_LIMIT_FOR_OVERSIZED_BBOX = 50

      api :POST, "/api/v1/locations/suggest.json", "Suggest a new location to add to the map"
      description "This doesn't actually create a new location, it just sends location information to region admins. Please send a region or lat/lon combo to get suggestions to the right people."
      param :location_name, String, desc: "Name of new location", required: true
      param :region_id, Integer, desc: "ID of the region that the location belongs in", required: false
      param :lat, String, desc: "Latitude", required: false
      param :lon, String, desc: "Longitude", required: false
      param :location_street, String, desc: "Street address of new location", required: false
      param :location_city, String, desc: "City of new location", required: false
      param :location_state, String, desc: "State of new location", required: false
      param :location_zip, String, desc: "Zip code of new location", required: false
      param :location_phone, String, desc: "Phone number of new location", required: false
      param :location_website, String, desc: "Website of new location", required: false
      param :location_type, String, desc: "Type of location", required: false
      param :location_operator, String, desc: "Machine operator of new location", required: false
      param :location_zone, String, desc: "Machine operator of new location", required: false
      param :location_all_ages, String, desc: "Whether the location is all ages. One of 'Yes', 'At Times', and 'No'", required: false
      param :location_payment_type, String, desc: "Whether the location is free to play. The only accepted value is 'Free Play'", required: false
      param :location_comments, String, desc: "Comments (max #{Location::MAX_DESCRIPTION_LENGTH} characters)", required: false
      param :place_id, String, desc: "Google Maps Place ID", required: false
      param :location_machines, String, desc: "List of machines at new location", required: false
      param :location_machines_ids, String, desc: "List of machine ids at new location", required: false
      formats [ "json" ]
      def suggest
        return unless (user = require_api_user)

        if params[:location_machines].blank? || params[:location_name].blank?
          return_response("Location name, and a list of machines are required", "errors")
          return
        end

        region = nil
        region = Region.find(params["region_id"]) unless params[:region_id].blank?

        error = send_new_location_notification(params, region, user)
        return return_response(error, "errors") if error

        return_response("Thanks for your submission! We'll review and add it soon. Be patient!", "msg")
      rescue ActiveRecord::RecordNotFound
        return_response("Failed to find region", "errors")
      end

      api :GET, "/api/v1/locations.json", "Fetch locations for all regions"
      api :GET, "/api/v1/region/:region/locations.json", "Fetch locations for a single region"
      description "This will also return a list of machines at each location"
      param :region, String, desc: "Name of the Region you want to see locations for", required: true
      param :by_location_name, String, desc: "Name of location to search for", required: false
      param :by_location_id, Integer, desc: "Location ID to search for. Pass multiple as by_location_id[]=1&by_location_id[]=2", required: false
      param :by_machine_id, Integer, desc: "Machine ID to find in locations. Returns locations with all variant models of the machine", required: false
      param :by_machine_single_id, Integer, desc: "Machine ID to find in locations, returns only exact version", required: false
      param :by_machine_group_id, String, desc: "Machine Group to search for", required: false
      param :by_machine_id_ic, Integer, desc: "Machine ID to find in locations, when Stern Insider Connected is enabled for that machine at that location. Returns locations with all variant models of the machine. ", required: false
      param :by_machine_single_id_ic, Integer, desc: "Machine ID to find in locations, when Stern Insider Connected is enabled for that machine at that location. Returns locations with exact model of the machine.", required: false
      param :manufacturer, String, desc: "Locations with machines from this manufacturer. Additional filtering required for this endpoint.", required: false
      param :by_machine_year, Integer, desc: "Locations with at least one machine manufacturered in this year. Additional filtering required for this endpoint.", required: false
      param :by_machine_year_gte, Integer, desc: "Locations with at least one machine manufactured in this year or later", required: false
      param :by_machine_year_lte, Integer, desc: "Locations with at least one machine manufactured in this year or earlier", required: false
      param :by_ipdb_id, Integer, desc: "IPDB ID to find in locations", required: false
      param :by_opdb_id, Integer, desc: "OPDB ID to find in locations", required: false
      param :by_machine_name, String, desc: "Find machine name in locations", required: false
      param :by_city_id, String, desc: "City to search for", required: false
      param :by_city_no_state, String, desc: "City to search for when that city is in a country that does not have state/provinces in the data", required: false
      param :by_state_id, String, desc: "State to search for. Matches location state field (often an abbreviation). Additional filtering required for this endpoint.", required: false
      param :by_country, String, desc: "Country to search for. Matches location country code, in all caps, such as 'US'. Additional filtering required for this endpoint.", required: false
      param :by_zone_id, Integer, desc: "Zone ID to search by", required: false
      param :by_operator_id, Integer, desc: "Operator ID to search by", required: false
      param :by_type_id, Integer, desc: "Location type ID to search by", required: false
      param :place_id, String, desc: "Google Maps Place ID for helping app to identify whether location exists", required: false
      param :by_at_least_n_machines, Integer, desc: "Only locations with N or more machines. Additional filtering required for this endpoint.", required: false
      param :by_at_least_n_machines_type, Integer, desc: "Only locations with N or more machines. Additional filtering required for this endpoint.", required: false
      param :by_is_stern_army, Integer, desc: "Send only locations labeled as Stern Army", required: false
      param :by_ic_active, :boolean, desc: "Send only locations that have at least one machine that is tagged as Stern Insider Connected. Additional filtering required for this endpoint.", required: false
      param :by_machine_type, String, desc: "Locations with machines of this type (em, ss, me). Additional filtering required for this endpoint.", required: false
      param :by_machine_display, String, desc: "Locations with machines with this display (alphanumeric, lcd, dmd, reels, lights). Additional filtering required for this endpoint.", required: false
      param :no_details, Integer, desc: "Omit lmx/condition data from pull. Additional filtering required for this endpoint.", required: false
      param :with_lmx, Integer, desc: "Include location machine details such as comments. Additional filtering required for this endpoint.", required: false
      param :regionless_only, Integer, desc: "Show only regionless locations", required: false
      param :by_all_ages, String, desc: "Send only all ages locations. Locations tagged 'Yes' or 'At Times' are both included. 'No' for not all ages. Additional filtering required for this endpoint.", required: false
      param :by_payment_type, String, desc: "Send only free play locations. Accepted values are 'Free Play' and 'No' (meaning not Free Play). Additional filtering required for this endpoint.", required: false
      formats [ "json" ]
      def index
        return return_response(FILTERING_REQUIRED_MSG, "errors") unless %i[region by_location_name by_location_id by_machine_id by_machine_single_id by_machine_group_id by_machine_id_ic by_machine_single_id_ic by_ipdb_id by_opdb_id by_machine_name by_city_id by_city_no_state by_zone_id by_operator_id by_type_id by_is_stern_army regionless_only place_id].any? { params[_1].present? }
        return return_response("no_details param is required with by_is_stern_army", "errors") if params[:by_is_stern_army].present? && params[:no_details].blank?

        except = params[:no_details] ? %i[phone website description created_at updated_at date_last_updated last_updated_by_user_id region_id users_count user_submissions_count] : nil

        locations = nil

        if params[:no_details]
          no_details_includes = params[:by_is_stern_army] ? [ :machines ] : [ :last_updated_by_user ]
          locations = apply_scopes(Location).includes(no_details_includes).order("locations.name").uniq
        elsif params[:with_lmx] && !params[:regionless_only]
          locations = apply_scopes(Location).includes({ location_machine_xrefs: %i[user machine_conditions] }, :machines, :last_updated_by_user).order("locations.name").uniq
        elsif params[:place_id].blank?
          locations = apply_scopes(Location).includes(:machines, :last_updated_by_user).order("locations.name").uniq
        end

        if params[:place_id]
          location_place_id = Location.exists?(place_id: params[:place_id])
          return_response(
            location_place_id,
            "locations",
          )
        elsif params[:by_is_stern_army]
          json_data = Rails.cache.fetch("stern_army_locations", expires_in: 1.hour) do
            locations.as_json(methods: %i[machine_names num_machines], root: false, except: except)
          end
          render json: { "locations" => json_data }, status: 200
        elsif params[:with_lmx] && !params[:regionless_only]
          return_response(
            locations,
            "locations",
            params[:no_details] ? nil : [ location_machine_xrefs: { include: { machine_conditions: { methods: :username }, machine: { methods: :machine_group_id } }, methods: :last_updated_by_username } ],
            %i[last_updated_by_username num_machines],
            200,
            except
          )
        else
          return_response(
            locations,
            "locations",
            params[:no_details] ? nil : [ location_machine_xrefs: { include: { machine: { except: %i[created_at opdb_img opdb_img_height opdb_img_width ic_eligible is_active machine_type machine_display] } }, except: %i[user_id] } ],
            %i[last_updated_by_username num_machines],
            200,
            except
          )
        end
      end

      api :PUT, "/api/v1/locations/:id.json", "Update attributes on a location"
      param :id, Integer, desc: "ID of location", required: true
      param :description, String, desc: "Description of location (max #{Location::MAX_DESCRIPTION_LENGTH} characters)", required: false
      param :website, String, desc: "Website of location", required: false
      param :phone, String, desc: "Phone number of location", required: false
      param :location_type, Integer, desc: "ID of location type", required: false
      param :operator_id, Integer, desc: "ID of the operator", required: false
      param :all_ages, String, desc: "Whether the location is all ages. One of 'Yes', 'At Times'", required: false
      param :payment_type, String, desc: "Whether the location is free to play. The only accepted value is 'Free Play'", required: false
      formats [ "json" ]
      def update
        location = Location.find(params[:id])
        return unless (user = require_api_user)

        values, message_type = location.update_metadata(
          user,
          description: params[:description],
          website: params[:website],
          phone: params[:phone],
          location_type_id: params[:location_type],
          operator_id: params[:operator_id],
          all_ages: params[:all_ages],
          payment_type: params[:payment_type]
        )

        return_response(values, message_type)
      rescue ActiveRecord::RecordNotFound
        return_response("Failed to find location", "errors")
      end

      api :GET, "/api/v1/locations/closest_by_lat_lon.json", "Returns the closest location to transmitted lat/lon"
      description "This sends you the closest location to your lat/lon (defaults to within #{MAX_MILES_TO_SEARCH_FOR_CLOSEST_LOCATION} miles). It includes a list of machines at the location."
      param :lat, String, desc: "Latitude", required: true
      param :lon, String, desc: "Longitude", required: true
      param :by_type_id, Integer, desc: "Location type ID to search by", required: false
      param :manufacturer, String, desc: "Locations with machines from this manufacturer", required: false
      param :by_machine_id, Integer, desc: "Machine ID to find in locations", required: false
      param :by_machine_single_id, Integer, desc: "Machine ID to find in locations, returns only exact version", required: false
      param :by_machine_group_id, String, desc: "Machine Group to search for", required: false
      param :by_machine_id_ic, Integer, desc: "Machine ID to find in locations, when Stern Insider Connected is enabled for that machine at that location. Returns locations with all variant models of the machine", required: false
      param :by_machine_single_id_ic, Integer, desc: "Machine ID to find in locations, when Stern Insider Connected is enabled for that machine at that location. Returns locations with exact model of the machine", required: false
      param :by_machine_year, Integer, desc: "Locations with at least one machine manufacturered in this year", required: false
      param :by_machine_year_gte, Integer, desc: "Locations with at least one machine manufactured in this year or later", required: false
      param :by_machine_year_lte, Integer, desc: "Locations with at least one machine manufactured in this year or earlier", required: false
      param :by_operator_id, Integer, desc: "Operator ID to search by", required: false
      param :by_at_least_n_machines, Integer, desc: "Only locations with N or more machines", required: false
      param :by_at_least_n_machines_type, Integer, desc: "Only locations with N or more machines", required: false
      param :by_machine_type, String, desc: "Locations with machines of this type (em, ss, me)", required: false
      param :by_machine_display, String, desc: "Locations with machines with this display (alphanumeric, lcd, dmd, reels, lights)", required: false
      param :max_distance, String, desc: 'Closest location within "max_distance" miles, with a max of 500', required: false
      param :no_details, Integer, desc: "Omit data that app does not need from pull", required: false
      param :send_all_within_distance, String, desc: "Send all locations within max_distance param, or #{MAX_MILES_TO_SEARCH_FOR_CLOSEST_LOCATION} miles.", required: false
      param :by_all_ages, String, desc: "Send only all ages locations. Locations tagged 'Yes' or 'At Times' are both included. 'No' for not all ages.", required: false
      param :by_payment_type, String, desc: "Send only free play locations. Accepted values are 'Free Play' and 'No' (meaning not Free Play).", required: false
      formats [ "json" ]
      def closest_by_lat_lon
        if params[:max_distance].blank?
          max_distance = MAX_MILES_TO_SEARCH_FOR_CLOSEST_LOCATION
        elsif !params[:no_details] && params[:max_distance].to_i > 500
          max_distance = 500
        elsif params[:no_details] && params[:max_distance].to_i > 800
          max_distance = 800
        else
          max_distance = params[:max_distance].to_i
        end

        except = params[:no_details] ? %i[country last_updated_by_user_id description region_id zone_id website phone users_count user_submissions_count] : nil

        closest_locations = apply_scopes(Location).includes(:machines).near([ params[:lat], params[:lon] ], max_distance).uniq

        if !closest_locations.empty? && !params[:send_all_within_distance]
          return_response(closest_locations.first, "location", [], %i[machine_names machine_ids num_machines], 200, except)
        elsif !closest_locations.empty?
          return_response(closest_locations, "locations", [], %i[machine_names machine_ids num_machines], 200, except)
        else
          return_response("No locations within #{max_distance} miles.", "errors")
        end
      end

      api :GET, "/api/v1/locations/within_bounding_box(.:format)", "Returns locations within transmitted bounding box"
      description "This sends locations within the sw_corner and ne_corner bounding box. It includes a list of machines at the location. If the bounding box diagonal exceeds #{MAX_BBOX_DIAGONAL_MILES_FOR_UNLIMITED_RESULTS} miles and no limit param and no_details != 2 is sent, results are capped at #{FORCED_LIMIT_FOR_OVERSIZED_BBOX} and pagination metadata is included in the response. Each location includes fave_count, the number of users who have saved it."
      param :swlat, String, "SW_Latitude", required: true
      param :swlon, String, "SW_Longitude", required: true
      param :nelat, String, "NE_Latitude", required: true
      param :nelon, String, "NE_Longitude", required: true
      param :by_type_id, Integer, desc: "Location type ID to search by", required: false
      param :manufacturer, String, desc: "Locations with machines from this manufacturer. Multiple manufacturers can be chained together like manufacturer[]=Stern&manufacturer[]=Bally etc.", required: false
      param :by_machine_id, Integer, desc: "Machine ID to find in locations, returns all versions in group. Multiple IDs can be chained together like by_machine_id[]=111&by_machine_id[]=222 etc.", required: false
      param :by_machine_single_id, Integer, desc: "Machine ID to find in locations, returns only exact version. Multiple IDs can be chained together like by_machine_single_id[]=111&by_machine_single_id[]=22.", required: false
      param :by_machine_group_id, String, desc: "Machine Group ID to find in locations. Multiple IDs can be chained together like by_machine_group_id[]=111&by_machine_group_id[]=22.", required: false
      param :by_machine_id_ic, Integer, desc: "Machine ID to find in locations, when Stern Insider Connected is enabled for that machine at that location. Returns locations with any variant models of the machine. Multiple IDs can be chained together like by_machine_id_ic[]=111&by_machine_id_ic[]=22.", required: false
      param :by_machine_single_id_ic, Integer, desc: "Machine ID to find in locations, when Stern Insider Connected is enabled for that machine at that location. Returns locations with exact model of the machine. Multiple IDs can be chained together like by_machine_single_id_ic[]=111&by_machine_single_id_ic[]=22.", required: false
      param :by_machine_year, Integer, desc: "Locations with at least one machine manufacturered in this year. Multiple years can be chained together by_machine_year[]=1980&by_machine_year[]=1982.", required: false
      param :by_machine_year_gte, Integer, desc: "Locations with at least one machine manufactured in this year or later", required: false
      param :by_machine_year_lte, Integer, desc: "Locations with at least one machine manufactured in this year or earlier", required: false
      param :by_operator_id, Integer, desc: "Operator ID to search by", required: false
      param :by_ic_active, :boolean, desc: "Send only locations that have at least one machine that is tagged as Stern Insider Connected", required: false
      param :user_faved, Integer, desc: "User ID of Faved Locations", required: false
      param :not_in_life_list, Integer, desc: "User ID. Send only locations that have at least one machine that is not in this user's life list", required: false
      param :by_ipdb_id, Integer, desc: "IPDB ID to find in locations. Multiple IDs can be chained together like by_ipdb_id[]=4565&by_ipdb_id[]=2345.", required: false
      param :by_opdb_id, Integer, desc: "OPDB ID to find in locations. Multiple IDs can be chained together like by_opdb_id[]=4565&by_opdb_id[]=2345.", required: false
      param :by_at_least_n_machines, Integer, desc: "Only locations with N or more machines", required: false
      param :by_at_least_n_machines_type, Integer, desc: "Only locations with N or more machines", required: false
      param :by_machine_type, String, desc: "Locations with machines of this type (em, ss, me). Multiple types can be chained together like by_machine_type[]=ss&by_machine_type[]=em.", required: false
      param :by_machine_display, String, desc: "Locations with machines with this display (alphanumeric, lcd, dmd, reels, lights). Multiple display types can be chained together like by_machine_display[]=dmd&by_machine_display[]=reels.", required: false
      param :no_details, Integer, desc: "Omit data that app does not need from pull (options include '1' or '2')", required: false
      param :by_all_ages, String, desc: "Send only all ages locations. Locations tagged 'Yes' or 'At Times' are both included. 'No' for not all ages.", required: false
      param :by_payment_type, String, desc: "Send only free play locations. Accepted values are 'Free Play' and 'No' (meaning not Free Play).", required: false
      param :limit, Integer, desc: "Limit results to a quantity and include pagination metadata in response", required: false
      param :order_by, String, desc: "Order results descending by a field in the locations scope. Allowed fields are date_last_updated, updated_at, name, machine_count, fave_count, distance. Ties are broken by name. Otherwise, sorts by location ID. Using distance requires user_lat and user_lon params"
      param :machines_only, Integer, desc: "When set to '1', returns only a flat list of unique machine_ids found across all matching locations. No location data is included.", required: false
      formats %w[json geojson]
      def within_bounding_box
        order_field = params[:order_by].to_s.downcase
        if %w[updated_at date_last_updated machine_count fave_count].include?(order_field)
          order_by = "locations.#{order_field} desc nulls last, locations.name asc, locations.id asc"
        elsif order_field == "name"
          order_by = "locations.name asc"
        else
          order_by = "locations.id desc"
        end

        if params[:no_details] == "1"
          except = %i[last_updated_by_user_id description region_id zone_id website phone ic_active is_stern_army date_last_updated created_at users_count user_submissions_count place_id]
          includes = %i[machine_names_first machine_ids num_machines]
        elsif params[:no_details] == "2"
          except = %i[street city state zip country updated_at location_type_id operator_id country last_updated_by_user_id description region_id zone_id website phone ic_active is_stern_army date_last_updated created_at users_count user_submissions_count place_id all_ages payment_type fave_count]
          includes = []
        else
          except = []
          includes = %i[machine_names_first machine_ids num_machines]
        end

        bounds = [ params[:swlat], params[:swlon], params[:nelat], params[:nelon] ]

        if params[:machines_only] == "1"
          location_ids = apply_scopes(Location).within_bounding_box(bounds).pluck(:id)
          machine_ids = LocationMachineXref.where(location_id: location_ids).distinct.pluck(:machine_id)
          render json: { machine_ids: machine_ids }
          return
        end

        bbox_diagonal_miles = Geocoder::Calculations.distance_between([ params[:swlat].to_f, params[:swlon].to_f ], [ params[:nelat].to_f, params[:nelon].to_f ])
        force_limit = params[:limit].blank? && params[:no_details] != "2" && bbox_diagonal_miles > MAX_BBOX_DIAGONAL_MILES_FOR_UNLIMITED_RESULTS
        paginated = params[:limit].present? || force_limit
        pagy_limit_override = force_limit ? { limit: FORCED_LIMIT_FOR_OVERSIZED_BBOX } : {}

        if params[:user_faved]
          user = User.find(params[:user_faved])
          fave_locations = UserFaveLocation.select(:location_id).where(user_id: user)

          if paginated
            @pagy, locations_within = pagy(apply_scopes(Location.where(id: fave_locations)).includes(:machines).within_bounding_box(bounds).order(order_by).distinct, **pagy_limit_override)
          else
            locations_within = apply_scopes(Location.where(id: fave_locations)).includes(:machines).within_bounding_box(bounds).order(order_by).uniq
          end
        elsif params[:no_details] == "2"
          locations_within = apply_scopes(Location).within_bounding_box(bounds).order(order_by).uniq
        else
          if !paginated
            locations_within = apply_scopes(Location).includes(:machines).within_bounding_box(bounds).order(order_by).uniq
          elsif params[:limit].present? && params[:user_lat] && params[:user_lon] && params[:order_by] == "distance"
            @pagy, locations_within = pagy(apply_scopes(Location).includes(:machines).within_bounding_box(bounds)
              .select("locations.*, #{Geocoder::Sql.full_distance(params[:user_lat], params[:user_lon], :lat, :lon)} AS distance")
              .order("distance ASC"))
            @pagy_hash = @pagy.data_hash(data_keys: %i[count first_url previous_url next_url page pages page_url previous next from to in last last_url limit options])
          else
            @pagy, locations_within = pagy(apply_scopes(Location).includes(:machines).within_bounding_box(bounds).order(order_by).distinct, **pagy_limit_override)
            @pagy_hash = @pagy.data_hash(data_keys: %i[count first_url previous_url next_url page pages page_url previous next from to in last last_url limit options])
          end
        end

        if params[:format] == "geojson" && params[:no_details] == "2"
          locations_geojson = locations_within.map do |location|
            {
              type: "Feature",
              id: location.id,
              geometry: {
                type: "Point",
                coordinates: [ location.lon.to_f, location.lat.to_f ]
              },
              properties: {
                name: location.name,
                machine_count: location.machine_count
              }
            }
          end

          container_geojson = {
            type: "FeatureCollection",
            features: locations_geojson
          }
        end

        if !locations_within.empty?
          respond_to do |format|
            if paginated
              format.json { return_response(locations_within, "locations", [], includes, 200, except, true) }
            else
              format.json { return_response(locations_within, "locations", [], includes, 200, except, nil) }
            end
            format.geojson { render json: container_geojson.to_json }
          end
        else
          return_response("No locations found within bounding box.", "errors")
        end
      end

      api :GET, "/api/v1/locations/closest_by_address.json", "Returns the closest location to transmitted address"
      description "This sends you the closest location to your address (defaults to within #{MAX_MILES_TO_SEARCH_FOR_CLOSEST_LOCATION} miles). It includes a list of machines at the location."
      param :address, String, desc: "Address", required: true
      param :max_distance, String, desc: 'Closest location within "max_distance" miles, max 500', required: false
      param :send_all_within_distance, String, desc: "Send all locations within max_distance param, or #{MAX_MILES_TO_SEARCH_FOR_CLOSEST_LOCATION} miles.", required: false
      param :no_details, Integer, desc: "Omit data that app does not need from pull", required: false
      param :by_ic_active, :boolean, desc: "Send only locations that have at least one machine that is tagged as Stern Insider Connected", required: false
      param :manufacturer, String, desc: "Locations with machines from this manufacturer", required: false
      param :by_machine_type, String, desc: "Locations with machines of this type (em, ss, me)", required: false
      param :by_machine_display, String, desc: "Locations with machines with this display (alphanumeric, lcd, dmd, reels, lights)", required: false
      param :by_machine_id, Integer, desc: "Machine ID to find in locations, returns all versions in group", required: false
      param :by_machine_single_id, Integer, desc: "Machine ID to find in locations, returns only exact version", required: false
      param :by_machine_group_id, String, desc: "Machine Group to search for", required: false
      param :by_machine_id_ic, Integer, desc: "Machine ID to find in locations, when Stern Insider Connected is enabled for that machine at that location. Returns locations with all variant models of the machine", required: false
      param :by_machine_single_id_ic, Integer, desc: "Machine ID to find in locations, when Stern Insider Connected is enabled for that machine at that location. Returns locations with exact model of the machine", required: false
      param :by_machine_year, Integer, desc: "Locations with at least one machine manufacturered in this year", required: false
      param :by_machine_year_gte, Integer, desc: "Locations with at least one machine manufactured in this year or later", required: false
      param :by_machine_year_lte, Integer, desc: "Locations with at least one machine manufactured in this year or earlier", required: false
      param :by_all_ages, String, desc: "Send only all ages locations. Locations tagged 'Yes' or 'At Times' are both included. 'No' for not all ages.", required: false
      param :by_payment_type, String, desc: "Send only free play locations. Accepted values are 'Free Play' and 'No' (meaning not Free Play).", required: false
      formats [ "json" ]
      def closest_by_address
        if params[:max_distance].blank?
          max_distance = MAX_MILES_TO_SEARCH_FOR_CLOSEST_LOCATION
        elsif !params[:no_details] && params[:max_distance].to_i > 500
          max_distance = 500
        elsif params[:no_details] && params[:max_distance].to_i > 800
          max_distance = 800
        else
          max_distance = params[:max_distance].to_i
        end

        except = params[:no_details] ? %i[country last_updated_by_user_id description region_id zone_id website phone users_count user_submissions_count] : nil

        lat, lon = ""
        unless params[:address].blank?
          if Rails.env.test?
            # hardcode a PDX lat/lon during tests
            lat = 45.590502800000
            lon = -122.754940100000
          else
            results = Geocoder.search(params[:address], lookup: :here)
            results = Geocoder.search(params[:address]) if results.blank?
            if results.present?
              lat, lon = results.first.coordinates
            end
          end
        end

        closest_location = apply_scopes(Location).includes(:machines).near([ lat, lon ], max_distance).first
        location_details = [ location_machine_xrefs: { include: { machine: { methods: :machine_group_id, except: params[:no_details] ? %i[is_active created_at updated_at] : nil } }, except: params[:no_details] ? %i[created_at updated_at user_id] : nil } ]

        if params[:send_all_within_distance]
          closest_locations = apply_scopes(Location).includes(:machines).near([ lat, lon ], max_distance)
          return_response(closest_locations, "locations", location_details, %i[machine_names machine_ids num_machines], 200, except)
        elsif closest_location
          return_response(closest_location, "location", location_details, %i[machine_names machine_ids num_machines], 200, except)
        else
          return_response("No locations within #{max_distance} miles.", "errors")
        end
      end

      api :GET, "/api/v1/locations/:id.json", "Display the details of this location"
      description "Includes fave_count, the number of users who have saved this location."
      param :id, Integer, desc: "ID of location", required: true
      param :no_details, Integer, desc: "Omit lmx/condition data from pull. When no_details=1 and user_id is included, each lmx includes an in_life_list boolean; no_details=2 includes the first 5 machines and a count of machine - optimized for when you click a map marker on the app and it displays in the bottom sheet", required: false
      param :metadata_only, Integer, desc: "Omit entire lmx list from pull - optimized for the app in order to refetch a small subset of location data after a particular update", required: false
      param :user_id, Integer, desc: "When included with no_details=1, each lmx includes an in_life_list boolean for this user", required: false
      formats [ "json" ]
      def show
        location = nil

        if params[:no_details] == "1"
          location = Location.includes(:location_machine_xrefs, :last_updated_by_user).find(params[:id])
          methods = %i[last_updated_by_username last_updated_by_operator_id last_updated_by_admin_title last_updated_by_contributor_rank last_updated_by_flag last_updated_by_user_deleted operator_has_email operator_email_opt_in operator_phone_opt_in operator_website num_machines lpx_count upcoming_events_count]
          except = %i[zone_id created_at region_id is_stern_army]

          if params[:user_id].present?
            life_list_machine_ids = UserMachineXref.where(user_id: params[:user_id], machine_id: location.location_machine_xrefs.map(&:machine_id)).pluck(:machine_id).to_set
            location.location_machine_xrefs.each { |lmx| lmx.in_life_list = life_list_machine_ids.include?(lmx.machine_id) }
            includes = [ location_machine_xrefs: { methods: :in_life_list } ]
          else
            includes = [ :location_machine_xrefs ]
          end
        elsif params[:metadata_only] == "1"
          location = Location.includes(:last_updated_by_user).find(params[:id])
          includes = []
          methods = %i[last_updated_by_username last_updated_by_operator_id last_updated_by_admin_title last_updated_by_contributor_rank last_updated_by_flag last_updated_by_user_deleted num_machines]
          except = %i[zone_id created_at region_id is_stern_army]
        elsif params[:no_details] == "2"
          location = Location.includes(:machines).find(params[:id])
          includes = []
          methods = %i[machine_names_first_no_year num_machines]
          except = %i[phone website updated_at region_id description operator_id date_last_updated last_updated_by_user_id ic_active zone_id created_at is_stern_army users_count user_submissions_count place_id]
        else
          location = Location.includes(location_machine_xrefs: [ :user, :machine, { machine_conditions: :user }, { machine_score_xrefs: :user } ]).find(params[:id])
          includes = [ location_machine_xrefs: { include: { machine_conditions: { methods: %i[username operator_id admin_title contributor_rank flag] }, machine_score_xrefs: { methods: %i[username operator_id admin_title contributor_rank flag] } }, methods: %i[last_updated_by_username name manufacturer year] } ]
          methods = %i[last_updated_by_username last_updated_by_operator_id last_updated_by_admin_title last_updated_by_contributor_rank last_updated_by_flag num_machines upcoming_events_count]
          except = []
        end

        return_response(
          location,
          nil,
          includes,
          methods,
          200,
          except
        )
      rescue ActiveRecord::RecordNotFound
        return_response("Failed to find location", "errors")
      end

      api :GET, "/api/v1/locations/:id/picture_details.json", "Get info about all pictures at a location"
      param :id, Integer, desc: "Location id", required: true
      param :thumbnail, Integer, desc: "Return 200x200 thumbnail variants instead of full-size", required: false
      formats [ "json" ]
      def picture_details
        location = Location.find(params[:id])

        pictures = []
        resize = params[:thumbnail] ? [ 240, 240 ] : [ 1200, 1200 ]

        location.location_picture_xrefs.includes(photo_attachment: :blob).order(id: :desc).each do |lpx|
          next if lpx.photo.id.nil?
          if Rails.env.test?
            pictures.push(
              id: lpx.id,
              url: rails_representation_url(lpx.photo)
            )
          else
            pictures.push(
              id: lpx.id,
              url: rails_representation_url(lpx.photo.variant(resize_to_limit: resize).processed)
            )
          end
        end
        return_response(pictures, "pictures")
      rescue ActiveRecord::RecordNotFound
        return_response("Failed to find location", "errors")
      end

      api :GET, "/api/v1/locations/:id/machine_details.json", "Display the details of the machines at this location"
      param :id, Integer, desc: "ID of location", required: true
      param :machines_only, Integer, desc: "Simple list of only machine names", required: false
      formats [ "json" ]
      def machine_details
        location = Location.find(params[:id])

        machines = []
        if params[:machines_only]
          machines = location.machine_names
        else
          location.machines.sort_by(&:name).each do |m|
            machines.push(
              id: m.id,
              name: m.name,
              year: m.year,
              manufacturer: m.manufacturer,
              ipdb_id: m.ipdb_id,
              opdb_id: m.opdb_id
            )
          end
        end

        return_response(machines, "machines")
      rescue ActiveRecord::RecordNotFound
        return_response("Failed to find location", "errors")
      end

      api :PUT, "/api/v1/locations/:id/confirm.json", "Confirm location information"
      formats [ "json" ]
      def confirm
        return unless (user = require_api_user)

        location = Location.find(params[:id])
        location.confirm(user)

        return_response("Thanks for confirming the line-up at this location!", "msg")
      rescue ActiveRecord::RecordNotFound
        return_response("Failed to find location", "errors")
      end

      api :GET, "/api/v1/locations/autocomplete_city.json", "Send back a list of cities in the DB that fit your search criteria"
      param :name, String, desc: "city/state name part", required: true
      formats [ "json" ]
      def autocomplete_city
        if params.fetch(:name, "").length > 2
          locations = Location.matching_words(:city, params[:name]).sort_by(&:city).map do |l|
            suffix = if l.state.present?
              ", #{l.state}"
            elsif l.country.present?
              country_name = Flag[l.country.downcase]
              country_name ? ", #{country_name}" : ""
            else
              ""
            end
            { label: "#{l.city}#{suffix}", value: "#{l.city}#{l.state.present? ? ", #{l.state}" : ""}", city: l.city, state: l.state.presence, country: l.country }
          end
        else
          locations = []
        end

        return_response(
          locations.uniq,
          nil,
          []
        )
      end

      api :GET, "/api/v1/locations/autocomplete.json", "Send back fuzzy search results of search params"
      param :name, String, desc: "name to fuzzy search with", required: true
      formats [ "json" ]
      def autocomplete
        if params.fetch(:name, "").length > 2
          locations = Location.autocomplete_by_name(params[:name]).map { |l| { label: "#{l.name} (#{l.city}#{l.state.blank? ? '' : ', '}#{l.state})", value: l.name, id: l.id, city: l.city, state: l.state.presence, country: l.country } }
        else
          locations = []
        end

        return_response(
          locations,
          nil,
          []
        )
      end

      api :GET, "/api/v1/locations/top_cities.json", "Fetch top 10 cities by number of locations"
      description "Fetch top 10 cities by number of locations"
      formats [ "json" ]
      def top_cities
        top_cities = Rails.cache.fetch("stats_top_cities", expires_in: 1.hour) { Location.top_cities(10) }

        return_response(top_cities, nil)
      end

      api :GET, "/api/v1/locations/top_cities_by_machine.json", "Fetch top 10 cities by number of machines"
      description "Fetch top 10 cities by number of machines"
      formats [ "json" ]
      def top_cities_by_machine
        top_cities_by_machine = Rails.cache.fetch("stats_top_cities_by_machine", expires_in: 1.hour) { Location.top_cities_by_machine(10) }

        return_response(top_cities_by_machine, nil)
      end

      api :GET, "/api/v1/locations/type_count.json", "Fetch a count of each location type"
      description "Fetch a count of each location type"
      formats [ "json" ]
      def type_count
        l = Arel::Table.new("locations")
        t = Arel::Table.new("location_types")
        type_count = Location.select(
          [
            t[:name], Arel.star.count.as("type_count")
          ]
        ).joins(
          Location.arel_table.join(LocationType.arel_table).on(
            l[:location_type_id].eq(t[:id])
          ).join_sources
        ).order(:type_count).reverse_order.group(t[:name])

        return_response(type_count, nil)
      end

      api :GET, "/api/v1/locations/countries.json", "Fetch countries by number of locations"
      description "Fetch countries by number of locations"
      formats [ "json" ]
      def countries
        countries = Location.select(
          [
            :country, Arel.star.count.as("location_count")
          ]
        ).order(:location_count).reverse_order.group(:country)

        return_response(countries, nil)
      end

      api :GET, "/api/v1/locations/top_locations.json", "Fetch biggest locations by number of number"
      description "Fetch biggest locations by number of number"
      formats [ "json" ]
      def top_locations
        top_locations = Rails.cache.fetch("stats_top_locations", expires_in: 1.hour) { Location.biggest(25) }

        return_response(top_locations, nil)
      end

      api :GET, "/api/v1/locations/most_saved.json", "Fetch the 25 most saved locations"
      description "Fetch the 25 locations saved by the most users. Each location includes fave_count, the number of users who have saved it. Ties are broken by name."
      formats [ "json" ]
      def most_saved
        most_saved = Rails.cache.fetch("most_saved_locations_cache", expires_in: 1.hour) { Location.most_saved(25) }

        return_response(most_saved, nil)
      end

      api :GET, "/api/v1/locations/geocode_lat_lon", "Geocode address to lat/lon"
      description "Geocode address to lat/lon. Requires an api_token (param or X-Api-Token header)."
      param :address, String, desc: "Address", required: true
      param :api_token, String, desc: "API token (or send the X-Api-Token header)", required: false
      formats [ "json" ]
      def geocode_lat_lon
        return return_response("missing or wrong key", "errors") unless resolve_api_token || valid_legacy_geocode_key?

        lat_lon = ""
        if params[:address].present?
          results = Geocoder.search(params[:address], lookup: :here)
          results = Geocoder.search(params[:address]) if results.blank?
          lat_lon = results.first.coordinates if results.present?
        end
        return_response(lat_lon, "geocode_lat_lon")
      end

      private

      # TODO: remove (and unset GEOCODE_KEY) once app builds that bundle the key and send no api token have aged out
      def valid_legacy_geocode_key?
        expected = ENV["GEOCODE_KEY"].to_s
        key = params[:geocode_key].to_s
        expected.present? && key.present? && ActiveSupport::SecurityUtils.secure_compare(key, expected)
      end
    end
  end
end
