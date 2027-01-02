class PagesController < ApplicationController
  include FormSpamCheck

  SUBMISSION_TYPE_LABELS = {
    "add_location"      => "Add Location",
    "delete_location"   => "Delete Location",
    "suggest_location"  => "Suggest Location",
    "confirm_location"  => "Confirm Location",
    "location_metadata" => "Location Metadata",
    "new_lmx"           => "Add Machine",
    "remove_machine"    => "Remove Machine",
    "new_condition"     => "Machine Comment",
    "new_msx"           => "High Score",
    "ic_toggle"         => "IC Toggle",
    "new_picture"       => "New Picture",
    "remove_picture"    => "Remove Picture",
    "contact_us"        => "Contact Us"
  }.freeze
  CONTACT_THANKS_MSG = "Thanks for contacting us. We reply to nearly every message. Check your SPAM folder or whitelist admin@pinballmap.com".freeze
  CONTACT_FORM_EXPIRED_MSG = "Your message was not sent because the form expired. Please go back, copy your message, reload the page, and try again.".freeze
  CONTACT_SPAM_MSGS = {
    csrf: CONTACT_FORM_EXPIRED_MSG,
    form_token: CONTACT_FORM_EXPIRED_MSG,
    honeypot: "Your message was not sent because our spam check blocked it. Please go back and try again without using autofill.",
    too_fast: "Your message was not sent because the form was submitted too quickly. Please go back and try again."
  }.freeze
  respond_to :html, only: %i[set_activities]
  # contact_sent checks the token itself, so a stale one doesn't block logged-in users
  skip_forgery_protection only: :contact_sent
  before_action :authenticate_user!, only: %i[submitted_new_location photos]
  rate_limit to: 5, within: 10.minutes, only: :contact_sent, name: "pages_contact_sent"
  rate_limit to: 30, within: 1.minutes, only: :recent_activity, name: "pages_recent_activity"

  def contact_sent
    user = current_user

    if !user && (reason = form_spam_reason)
      return reject_contact(reason, CONTACT_SPAM_MSGS[reason])
    end

    return if is_bot? || params["contact_msg"].blank? || (!user && params["contact_email"].blank?)
    return reject_contact(:too_long, CONTACT_MESSAGE_TOO_LONG_MSG) if contact_message_too_long?(params["contact_msg"])
    return reject_contact(:security_question, "You failed the security test. Please go back and try again.") unless user || params["security_question"] =~ /pinball/i

    @contact_thanks = CONTACT_THANKS_MSG
    send_admin_notification({ email: params["contact_email"], name: params["contact_name"], message: params["contact_msg"] }, @region, user)
  end

  def about
    @links = {}
    @region.region_link_xrefs.each do |rlx|
      (@links[rlx.category && !rlx.category.blank? ? rlx.category : "Links"] ||= []) << rlx
    end

    @top_machines = Rails.cache.fetch("top_10_machines_region_#{@region.id}", expires_in: 1.hour) { Machine.top_by_region(@region.id, 10) }

    render "#{@region.name}/about" if lookup_context.find_all("#{@region.name}/about").any?
  end

  def stats
    @top_25 = Rails.cache.fetch("top_25_machines", expires_in: 1.hour) { Machine.top_by_location_count(25) }

    @locations_count_total = Location.all.count
    @machines_count_total = LocationMachineXref.all.count
    @users_count_total = User.all.count
    @user_submissions_total = UserSubmission.where(deleted_at: nil).count

    @user_submissions_by_year = Rails.cache.fetch("stats_user_submissions_by_year", expires_in: 1.hour) do
      UserSubmission.where(created_at: "2018-01-01T00:00:00.00-07:00"..Date.today.end_of_day, deleted_at: nil).group_by_year(:created_at).count
    end

    @user_submissions_week =
    Rails.cache.fetch("user_submissions_week_cache", expires_in: 1.hour) do
      UserSubmission.where("created_at >= ?", 1.week.ago).where(deleted_at: nil).count
    end

    @top_locations = Rails.cache.fetch("stats_top_locations", expires_in: 1.hour) { Location.biggest(25) }

    @most_saved_locations = Rails.cache.fetch("most_saved_locations_cache", expires_in: 1.hour) { Location.most_saved(25) }

    @top_users = Rails.cache.fetch("stats_top_users", expires_in: 1.hour) { User.top_by_submission_count(25) }

    @this_year = Time.now.year
    @last_year = (Time.now - 1.year).year

    @machine_adds_this_year, @machine_adds_last_year = [ @this_year, @last_year ].map do |year|
      Rails.cache.fetch("stats_machine_adds_#{year}", expires_in: 1.hour) { UserSubmission.machine_adds_by_name(year) }
    end

    @top_cities = Rails.cache.fetch("stats_top_cities", expires_in: 1.hour) { Location.top_cities(10) }

    label_order = SUBMISSION_TYPE_LABELS.values
    @user_submissions_type_count = Rails.cache.fetch("user_submissions_type_count_cache", expires_in: 1.hour) do
      UserSubmission.where(deleted_at: nil).group(:submission_type).count
    end.transform_keys { |k| SUBMISSION_TYPE_LABELS.fetch(k, k) }
       .sort_by { |k, _| label_order.index(k) || label_order.size }
       .to_h

    @user_submissions_type_count["Add Location"] = Rails.cache.fetch("locations_added_total_cache", expires_in: 1.hour) do
      Location.maximum(:id) || 0
    end

    @top_cities_by_machine = Rails.cache.fetch("stats_top_cities_by_machine", expires_in: 1.hour) { Location.top_cities_by_machine(10) }
  end

  def links
    redirect_to about_path
  end

  def high_rollers
    @high_rollers = @region.n_high_rollers(10)
  end

  def check_place_id
    render json: { duplicate: Location.exists?(place_id: params[:place_id]) }
  end

  def submitted_new_location
    error = send_new_location_notification(params, @region, current_user)

    if error
      flash.now[:alert] = "Your suggestion was not submitted. #{error}. Please go back and try again."
    else
      @submit_thanks = "Review can take 0-7 days. Do not re-submit or remind us (unless it's opening day).".freeze
    end
  end

  def suggest_new_location
    @operators = []
    @zones = []
    @states = []

    if @region
      @states = Location.where([ "region_id = ?", @region.id ]).where.not(state: [ nil, "" ]).map(&:state).uniq.sort
      @states.unshift("")

      @operators = Operator.where([ "region_id = ?", @region.id ]).map(&:name).uniq.sort
      @operators.unshift("")

      @zones = Zone.where([ "region_id = ?", @region.id ]).map(&:name).uniq.sort
      @zones.unshift("")
    end

    @location_types = LocationType.all.map(&:name).uniq.sort
    @location_types.unshift("")
  end

  def robots
    robots = File.read(Rails.root.join("config", "robots.#{Rails.env}.txt"))
    render plain: robots
  end

  def sitemap
    xml = Rails.cache.fetch("sitemap_xml", expires_in: 1.day) do
      @base_url = root_url(protocol: "https").chomp("/")
      @regions = Region.order(:name).pluck(:id, :name)
      @region_lastmods = Location.group(:region_id).maximum(:date_last_updated)
      @locations = Location.order(:id).pluck(:id, :date_last_updated)
      @machines, @machine_versions = machine_sitemap_entries
      render_to_string(template: "pages/sitemap", formats: [ :xml ], layout: false)
    end
    render xml: xml
  end

  def apple_app_site_association
    aasa = File.read(Rails.root + ".well-known/apple-app-site-association")
    render json: aasa
  end

  def app; end

  def privacy; end

  def store; end

  def faq
    @operators_count = Operator.all.count
  end

  def donate; end

  def profile; end

  def set_activities
    user = current_user
    raw_types = params[:submission_type].blank? ? %w[add_location new_lmx remove_machine new_condition confirm_location new_msx] : Array(params[:submission_type]).dup

    filter_own = raw_types.delete("your_activity").present? && user.present?
    requested_types = raw_types.presence || (filter_own ? %w[add_location new_lmx remove_machine new_condition confirm_location new_msx] : [])

    scope = UserSubmission.activity_scope(requested_types, user)
    scope = scope.where(region_id: @region.id) if @region
    scope = scope.where(user: user) if filter_own
    base = scope.where.not(submission: nil)
    scope = base.where.not(location_name: nil)
                .or(base.where(submission_type: "new_msx", user: user))
                .order("created_at DESC").includes([ :user, :location ])

    pagy_opts = params[:submission_type].present? ? { params: { submission_type: params[:submission_type] } } : {}
    @pagy, @recent_activity = pagy(scope, **pagy_opts)

    @region_fullname = @region.present? ? "the #{@region.full_name}" : ""

    respond_to do |format|
      format.html
    end
  end

  def recent_activity
    set_activities
    case request.request_method
    when "GET"
      render "pages/activity"
    when "POST"
      render partial: "shared/activity_item", locals: { show_location_link: true, page_activity: true }
    else
      p "unknown request_method: #{request.request_method}"
    end
  end

  def contact
    redirect_to about_path if @region
  end

  def flier; end

  def photos
    return redirect_to root_path unless current_user.admin?

    photos = LocationPictureXref.joins(:photo_attachment).includes(:location, photo_attachment: :blob).order(id: :desc)
    photos = photos.joins(:location).where(locations: { region_id: @region.id }) if @region

    @pagy, @photos = pagy(photos, limit: 10)
  end

  def home
    @locations_count_total = Location.all.count
    @machines_count_total = LocationMachineXref.all.count
    @all_regions = Region.order(:state, :full_name)

    @last_updated_time = Location.maximum(:updated_at)
  end

  def inspire_profile
    user = current_user.nil? ? nil : current_user

    redirect_to profile_user_path(user.id) if user
  end

  private

  def reject_contact(reason, message)
    logger.info("Contact form rejected: #{reason}")
    flash.now[:alert] = message
  end

  # Grouped versions share one page, canonicalized to the group's lowest machine id like MapsController#map
  def machine_sitemap_entries
    machines = Machine.pluck(:id, :machine_group_id)
    on_map_ids = LocationMachineXref.distinct.pluck(:machine_id).to_set
    group_canonical_ids = Machine.where.not(machine_group_id: nil).group(:machine_group_id).minimum(:id)
    lastmods = UserSubmission.where(submission_type: [ UserSubmission::NEW_LMX_TYPE, UserSubmission::REMOVE_MACHINE_TYPE ]).where.not(machine_id: nil).group(:machine_id).maximum(:created_at)

    entries = {}
    listed = Set.new
    versions = {}
    machines.each do |id, group_id|
      canonical_id = group_id ? group_canonical_ids[group_id] : id
      entries[canonical_id] = [ entries[canonical_id], lastmods[id] ].compact.max
      next unless on_map_ids.include?(id)

      listed << canonical_id
      versions[id] = lastmods[id] if group_id
    end
    [ entries.slice(*listed).sort.to_h, versions.sort.to_h ]
  end
end
