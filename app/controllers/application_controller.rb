class ApplicationController < ActionController::Base
  FILTERING_REQUIRED_MSG = "Filtering is required for this action. Please provide a filter when using this endpoint.".freeze
  AUTH_REQUIRED_MSG = "Authentication is required for this action. If you are using the app, you may need to confirm your account (see the email from us) or log out and back in.".freeze
  ACCOUNT_DISABLED_MSG = "account_disabled".freeze
  MAX_CONTACT_MESSAGE_LENGTH = 5000
  CONTACT_MESSAGE_TOO_LONG_MSG = "Your message is too long. Please keep it under #{MAX_CONTACT_MESSAGE_LENGTH} characters.".freeze
  COUNTRIES_WITHOUT_STATE =%w[AT BE DE EE GB FI FR HK HR HU NL NO PL PT NZ RO SI SE].freeze
  rate_limit to: 60, within: 1.minute, if: lambda { |req| req.bot? }, name: "bot"

  include Pagy::Method

  def append_info_to_payload(payload)
    if Rails.env.production?
      super
      payload[:user_id] = current_user&.id || @api_token_user_id
      payload[:bot_or_not] = browser.bot? ? "IsBot" : "NotBot"
      payload[:client] = "#{request.headers['Sec-Fetch-Site'] || 'NoFetch'}-#{request.xhr? ? 'Xhr' : 'NoXhr'}-#{request.cookies['_pbm_session'] ? 'Sess' : 'NoSess'}"
    end
  end

  def no_route
    render file: Rails.public_path.join("404.html"), status: :not_found, layout: false
  end

  def bot?
    browser.bot?
  end

  before_action :authenticate_from_token

  protect_from_forgery prepend: true
  before_action :configure_permitted_parameters, if: :devise_controller?
  before_action :detect_region
  before_action { @title_params = {} } # default to an un-set title
  after_action :flash_to_headers, :store_location

  rescue_from ActionView::MissingTemplate do
  end

  rescue_from CanCan::AccessDenied do |exception|
    redirect_to "/users/login", alert: exception.message
  end

  def normalize_array_params
    array_param_keys = %i[by_type_id by_location_id by_operator_id by_zone_id
                          by_machine_id by_machine_single_id by_machine_group_id
                          by_machine_id_ic by_machine_single_id_ic by_machine_year
                          by_ipdb_id by_opdb_id manufacturer by_machine_type by_machine_display
                          by_country by_state_name by_state_id by_all_ages]
    array_param_keys.each do |key|
      params[key] = [ params[key] ] if params[key].is_a?(String) && params[key].present?
    end
  end

  def flash_to_headers
    return unless request.xhr?

    response.headers["X-Message"] = flash_message
    response.headers["X-Message-Type"] = flash_type.to_s

    flash.discard
  end

  def add_host_info_to_subject(subject)
    server_name = request.host.match?(/pbmstaging/) ? "(STAGING) " : ""

    server_name + subject
  end

  # Returns an error message if the suggestion was rejected for its length
  def send_new_location_notification(params, region, user = nil)
    user_info = " by #{user.username} (#{user.email})"

    location_type = params["location_type"]&.is_a?(Integer) || params["location_type"]&.match?(/^[0-9]+$/) ? LocationType.find(params["location_type"]) : LocationType.find_by_name(params["location_type"])
    operator = params["location_operator"]&.is_a?(Integer) || params["location_operator"]&.match?(/^[0-9]+$/) ? Operator.find(params["location_operator"]) : Operator.find_by_name(params["location_operator"])
    zone = params["location_zone"]&.is_a?(Integer) || params["location_zone"]&.match?(/^[0-9]+$/) ? Zone.find(params["location_zone"]) : Zone.find_by_name(params["location_zone"])

    user_inputted_address = [ params["location_street"], params["location_city"], params["location_state"], params["location_zip"] ].join(", ")

    (geocoded_results, lat, lon, street, city, state, zip) = ""

    geocoded_results = Geocoder.search(user_inputted_address).first

    if geocoded_results.present?
      lat, lon = geocoded_results.coordinates
      # Without a number, Google only matched the street, so the submitted one may be more complete
      if geocoded_results.street_number.present? || params["location_street"].blank?
        street = SuggestedLocation.street_from(geocoded_results.formatted_address, geocoded_results.street_number)
      end
      zip = geocoded_results.postal_code
      city = geocoded_results.city if params["place_id"].blank?
      state = geocoded_results.state_code
    end

    region = region unless params[:region_id].blank? || region.blank?

    if region.blank?
      if geocoded_results.present?
        region = Region.near([ lat, lon ], :effective_radius).first
      else
        region = Region.near([ params[:lat], params[:lon] ], :effective_radius).first
      end
    end

    machine_name_list = ""
    machine_id_list = ""
    if !params["location_machines_ids"].nil?
      params["location_machines_ids"]&.each do |machine_id|
        machine = Machine.find_by(id: machine_id)
        machine_name_list = machine_name_list + machine.name_and_year + ", "
      end
      machine_id_list = params["location_machines_ids"]
    else
      machine_name_list = params["location_machines"]
      machine_id_list = params["location_machines"]
    end

    body = "Location Name: #{params['location_name']} Street: #{params['location_street']} City: #{params['location_city']} State: #{params['location_state']} Zip: #{params['location_zip']} Country: #{params['location_country']} Phone: #{params['location_phone']} Website: #{params['location_website']} Type: #{location_type ? location_type.name : ''} Operator: #{operator ? operator.name : ''} Zone: #{zone ? zone.name : ''} All Ages? #{params['location_all_ages']} Free Play? #{params['location_payment_type']} Comments: #{params['location_comments']} Machines: #{machine_name_list} Google Places ID: #{params['place_id']} (entered from #{request.remote_ip} via #{request.headers['AppVersion']} #{request.user_agent}#{user_info})"

    submitted_state = COUNTRIES_WITHOUT_STATE.include?(params["location_country"]) ? nil : (state || params["location_state"])

    sl = SuggestedLocation.create(region_id: region&.id, name: params["location_name"], street: street || params["location_street"], city: city || params["location_city"], state: submitted_state, zip: zip || params["location_zip"], country: params["location_country"], phone: params["location_phone"], website: params["location_website"], location_type: location_type, operator: operator, zone: zone, comments: params["location_comments"], machines: machine_name_list, place_id: params["place_id"], lat: lat, lon: lon, user_inputted_address: user_inputted_address, user_id: user.id, all_ages: params["location_all_ages"], payment_type: params["location_payment_type"])

    too_long = sl.errors.select { |error| error.type == :too_long }.map(&:full_message)
    return too_long.join(", ") if too_long.any?

    AdminMailer.with(to_users: ENV.fetch("EMAIL_ADMIN", "admin@pinballmap.com"), cc_users: Array(User.all.select(&:is_super_admin).map(&:email)) + Array(region&.users&.map(&:email)), subject: add_host_info_to_subject("Pinball Map - New location#{region ? ' (' + region.full_name + ')' : ''} - #{params['location_name']}"), location_name: params["location_name"], location_street: params["location_street"], location_city: params["location_city"], location_state: params["location_state"], location_zip: params["location_zip"], location_country: params["location_country"], location_phone: params["location_phone"], location_website: params["location_website"], location_type: location_type ? location_type.name : "", operator: operator ? operator.name : "", zone: zone ? zone.name : "", location_comments: params["location_comments"], location_machines: machine_name_list, location_all_ages: params["location_all_ages"], location_payment_type: params["location_payment_type"], admin_notes: sl.admin_notes, place_id: params["place_id"], remote_ip: request.remote_ip, headers: request.headers["AppVersion"], user_agent: request.user_agent, user_info: user_info, user_email: user.email).send_new_location_notification.deliver_later

    UserSubmission.create(region_id: region&.id, submission_type: UserSubmission::SUGGEST_LOCATION_TYPE, submission: body, user_id: user.id)
    User.increment_counter(:num_locations_suggested, user.id)
    nil
  end

  def contact_message_too_long?(message)
    TextLengthValidator.too_long?(message, MAX_CONTACT_MESSAGE_LENGTH)
  end

  def send_admin_notification(params, region, user = nil)
    sender_name = user&.username || params[:name]
    sender_string = user&.id ? "Username: #{user.username} User Email: #{user.email}" : "Their Name: #{params[:name]} Their Email: #{params[:email]}"
    body = "#{sender_string} Message: #{params[:message]} (entered from #{request.remote_ip} via #{request.headers['AppVersion']} #{request.user_agent})"

    AdminMailer.with(name: params[:name], email: params[:email], message: params[:message], user_name: user&.username, user_email: user&.email, to_users: ENV.fetch("EMAIL_ADMIN", "admin@pinballmap.com"), cc_users: Array(User.all.select(&:is_super_admin).map(&:email)) + Array(region&.users&.map(&:email)), subject: add_host_info_to_subject(region.nil? ? "Pinball Map - Message from #{sender_name}" : "Pinball Map - Message (#{region.full_name}) from #{sender_name}"), remote_ip: request.remote_ip, headers: request.headers["AppVersion"], user_agent: request.user_agent).send_admin_notification.deliver_later

    UserSubmission.create(region_id: region&.id, submission_type: UserSubmission::CONTACT_US_TYPE, submission: body, user_id: user&.id)
  end

  def notify_super_admins_of_api_token_request(api_token)
    history = ApiToken.disabled_history_summary(api_token.user, excluding: api_token)

    AdminMailer.with(
      to_users: ENV.fetch("EMAIL_ADMIN", "admin@pinballmap.com"),
      cc_users: Array(User.all.select(&:is_super_admin).map(&:email)),
      user_email: api_token.user.email,
      requested_use: api_token.requested_use,
      prior_revoked_count: history[:revoked],
      prior_denied_count: history[:denied],
      subject: add_host_info_to_subject("Pinball Map - New API token request - #{api_token.user.email}")
    ).send_api_token_request_notification.deliver_later
  end

  def notify_api_token_approved(api_token)
    AdminMailer.with(to_users: api_token.user.email, token: api_token.token).send_api_token_approved.deliver_later
  end

  def notify_api_token_denied(api_token)
    AdminMailer.with(to_users: api_token.user.email).send_api_token_denied.deliver_later
  end

  def return_response(data, root, includes = [], methods = [], http_status = 200, except = [], pagy = nil)
    json_data = data.as_json(include: includes, methods: methods, root: false, except: except)

    if pagy
      render json: { root => json_data, pagy: @pagy_hash }, status: http_status
    else
      render json: root.nil? ? json_data : { root => json_data }, status: http_status
    end
  end

  def allow_cors
    headers["Access-Control-Allow-Origin"] = "*"
    headers["Access-Control-Request-Method"] = "*"
    headers["Access-Control-Allow-Methods"] = %w[GET POST PUT DELETE OPTIONS].join(",")
    headers["Access-Control-Allow-Headers"] = %w[Origin Accept Content-Type X-Requested-With X-CSRF-Token].join(",")

    head(:ok) if request.request_method == "OPTIONS"
  end

  private

  def authenticate_from_token
    email = params[:user_email].presence || request.headers["X-User-Email"].presence
    token = params[:user_token].presence || request.headers["X-User-Token"].presence
    return unless email && token
    user = User.find_by(email: email)
    return unless user && token_matches?(user, token)
    sign_in(user, store: false)
  end

  def token_matches?(user, token)
    return false if user.authentication_token.blank? || token.blank?

    ActiveSupport::SecurityUtils.secure_compare(user.authentication_token.to_s, token.to_s)
  end

  def require_api_user
    if current_user.nil?
      email = params[:user_email].presence || request.headers["X-User-Email"].presence
      if email && User.exists?(email: email, is_disabled: true)
        render json: { error: ACCOUNT_DISABLED_MSG }, status: :forbidden
        return nil
      end
      return_response(AUTH_REQUIRED_MSG, "errors")
      return nil
    end

    current_user
  end

  def after_sign_out_path_for(*)
    request.referrer.match?(/admin/) ? root_path : request.referrer
  end

  NO_RETURN_PATHS = %w[/users/login /users/join /users/password/new /users/password/edit /users/confirmation /users/logout].freeze

  def store_location
    return unless request.get?

    session[:previous_url] = request.fullpath if !NO_RETURN_PATHS.include?(request.path) && !request.xhr?
  end

  def after_sign_in_path_for(*)
    session[:previous_url] || root_path
  end

  def flash_message
    %i[error warning notice].each do |type|
      return flash[type] unless flash[type].blank?
    end
  end

  def flash_type
    %i[error warning notice].each do |type|
      return type unless flash[type].blank?
    end
  end

  def mobile_device?
    if session[:mobile_param]
      session[:mobile_param] == "1"
    else
      (request.user_agent =~ /Mobile|webOS/) && (request.user_agent !~ /iPad/)
    end
  end

  helper_method :mobile_device?

  def is_bot?
    browser.bot?
  end

  helper_method :is_bot?

  def viewer_country
    return @viewer_country if defined?(@viewer_country)

    @viewer_country = if is_bot?
      nil
    else
      ip = Rails.env.development? ? "174.203.131.43" : request.remote_ip
      Geocoder.search(ip).first&.country_code.presence
    end
  rescue StandardError
    @viewer_country = nil
  end

  helper_method :viewer_country

  def user_life_list_machine_ids
    @user_life_list_machine_ids ||= current_user ? UserMachineXref.where(user_id: current_user.id).pluck(:machine_id).to_set : Set.new
  end

  helper_method :user_life_list_machine_ids

  # Always the viewer's own list, so shared links work for whoever opens them
  def life_list_filter_active?
    params[:not_in_life_list].present? && user_life_list_machine_ids.any?
  end

  helper_method :life_list_filter_active?

  protected

  def default_url_options
    if Rails.env.production?
      { host: "www.pinballmap.com", protocol: "https" }
    else
      { protocol: "http" }
    end
  end

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up) { |u| u.permit(:username, :email, :password, :password_confirmation, :remember_me) }
    devise_parameter_sanitizer.permit(:sign_in) { |u| u.permit(:login, :username, :email, :password, :remember_me) }
    devise_parameter_sanitizer.permit(:account_update) { |u| u.permit(:username, :email, :password, :password_confirmation, :current_password) }
  end

  def detect_region
    @region = Region.find_by_name(params[:region].downcase) if params[:region]&.is_a? String
  end
end
