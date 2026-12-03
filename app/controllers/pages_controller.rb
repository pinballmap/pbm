class PagesController < ApplicationController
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
  respond_to :html, only: %i[set_activities]
  before_action :authenticate_user!, only: %i[submitted_new_location photos]
  rate_limit to: 5, within: 10.minutes, only: :contact_sent, name: "pages_contact_sent"
  rate_limit to: 30, within: 1.minutes, only: :recent_activity, name: "pages_recent_activity"

  def contact_sent
    user = current_user.nil? ? nil : current_user
    return if is_bot? || params["contact_msg"].blank? || (!user && params["contact_email"].blank?) || params["contact_msg"].match?(/vape/) || params["contact_msg"].match?(/seo/)

    if user
      @contact_thanks = "Thanks for contacting us. We reply to nearly every message. Check your SPAM folder or whitelist admin@pinballmap.com".freeze
      send_admin_notification({ email: params["contact_email"], name: params["contact_name"], message: params["contact_msg"] }, @region, user)
    else
      if params["security_question"] =~ /pinball/i
        @contact_thanks = "Thanks for contacting us. We reply to nearly every message. Check your SPAM folder or whitelist admin@pinballmap.com".freeze
        send_admin_notification({ email: params["contact_email"], name: params["contact_name"], message: params["contact_msg"] }, @region, user)
      else
        flash.now[:alert] = "You failed the security test. Please go back and try again."
      end
    end
  end

  def about
    @links = {}
    @region.region_link_xrefs.each do |rlx|
      (@links[rlx.category && !rlx.category.blank? ? rlx.category : "Links"] ||= []) << rlx
    end

    @top_machines = LocationMachineXref
                    .includes(:machine)
                    .region(@region.name)
                    .select("machine_id, count(*) as machine_count")
                    .group(:machine_id)
                    .order("machine_count desc")
                    .limit(10)

    render "#{@region.name}/about" if lookup_context.find_all("#{@region.name}/about").any?
  end

  def stats
    @top_25 = Rails.cache.fetch("top_25_cache", expires_in: 1.hour) do
      ActiveRecord::Base.connection.exec_query("
select
  left(m.opdb_id,5) as opdb_id,
  split_part(min(m.name), ' (', 1) as machine_name,
  (array_agg(m.manufacturer ORDER BY m.year ASC))[1] as manufacturer,
  min(m.year) as year,
  min(m.id) as id,
  count(*) as machine_count
from
  location_machine_xrefs lmx inner join machines m on m.id=lmx.machine_id
  where m.opdb_id is not null
group by 1
order by 6 desc
limit 25")
    end

    @locations_count_total = Location.all.count
    @machines_count_total = LocationMachineXref.all.count
    @users_count_total = User.all.count
    @user_submissions_total = UserSubmission.all.count

    @user_submissions_all = Rails.cache.fetch("user_submissions_all_cache", expires_in: 1.hour) do
      UserSubmission.where(created_at: "2018-01-01T00:00:00.00-07:00"..Date.today.end_of_day, deleted_at: nil).select("created_at")
    end

    @user_submissions_week =
    Rails.cache.fetch("user_submissions_week_cache", expires_in: 1.hour) do
      UserSubmission.where("created_at >= ?", 1.week.ago).where(deleted_at: nil).count
    end

    @top_locations = Rails.cache.fetch("top_locations_cache", expires_in: 1.hour) do
      Location.order(machine_count: :desc).limit(25)
    end

    @top_users =
    Rails.cache.fetch("top_users_cache", expires_in: 1.hour) do
      User.where("user_submissions_count > 0").select([ "id", "username", "user_submissions_count" ]).order(user_submissions_count: :desc).limit(25)
    end

    @this_year = Time.now.year
    @last_year = (Time.now - 1.year).year

    @machines_this_year = Machine.where(year: @this_year)
    @machines_last_year = Machine.where(year: @last_year)

    @machine_adds_this_year =
    Rails.cache.fetch("machine_adds_this_year_cache", expires_in: 1.hour) do
      UserSubmission.joins(:machine).where(machine_id: @machines_this_year, submission_type: %w[new_lmx], created_at: Time.now.beginning_of_year..Time.now.end_of_year).where(deleted_at: nil).select([ "created_at" ])
    end

    @machine_adds_last_year =
    Rails.cache.fetch("machine_adds_last_year_cache", expires_in: 1.hour) do
      UserSubmission.joins(:machine).where(machine_id: @machines_last_year, submission_type: %w[new_lmx], created_at: (Time.now - 1.year).beginning_of_year..Time.now.end_of_year).where(deleted_at: nil).select([ "created_at" ])
    end

    @top_cities = Rails.cache.fetch("top_cities_cache", expires_in: 1.hour) do
      Location.select(
        [
          :city, :state, Arel.star.count.as("location_count")
        ]
      ).order(:location_count).reverse_order.group(:city, :state).limit(10)
    end

    label_order = SUBMISSION_TYPE_LABELS.values
    @user_submissions_type_count = Rails.cache.fetch("user_submissions_type_count_cache", expires_in: 1.hour) do
      UserSubmission.where(deleted_at: nil).group(:submission_type).count
    end.transform_keys { |k| SUBMISSION_TYPE_LABELS.fetch(k, k) }
       .sort_by { |k, _| label_order.index(k) || label_order.size }
       .to_h

    @user_submissions_type_count["Add Location"] = Rails.cache.fetch("locations_added_total_cache", expires_in: 1.hour) do
      Location.maximum(:id) || 0
    end

    @top_cities_by_machine = Rails.cache.fetch("top_cities_by_machine_cache", expires_in: 1.hour) do
      xid = Arel::Table.new("location_machine_xrefs")
      lid = Arel::Table.new("locations")
      Location.select(
        [
          :city, :state, Arel.star.count.as("machines_count")
        ]
      ).joins(
        Location.arel_table.join(LocationMachineXref.arel_table).on(xid[:location_id].eq(lid[:id])).join_sources
      ).order(:machines_count).reverse_order.group(:city, :state).limit(10)
    end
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
    @submit_thanks = "Review can take 0-7 days. Do not re-submit or remind us (unless it's opening day).".freeze

    user = current_user
    send_new_location_notification(params, @region, user)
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
