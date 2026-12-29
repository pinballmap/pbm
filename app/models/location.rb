class Location < ApplicationRecord
  include WordSearchable

  has_paper_trail only: %i[name street city state region zone lat lon is_stern_army]

  MAX_DESCRIPTION_LENGTH = 1000
  NOT_VALUE = "No"
  ALL_AGES_VALUES = [ "Yes", "At Times", NOT_VALUE ]
  PAYMENT_TYPE_VALUES = [ "Free Play", NOT_VALUE ]
  ALL_AGES_OPTIONS = [ [ "Yes", "Yes" ], [ "At Times", "At Times" ], [ "Not All Ages", NOT_VALUE ] ]
  PAYMENT_TYPE_OPTIONS = [ [ "Free Play", "Free Play" ], [ "Not Free Play", NOT_VALUE ] ]

  LIST_COLUMNS = %w[id lat lon name location_type_id street city state zip country machine_count all_ages payment_type fave_count date_last_updated].freeze
  LIST_SORTS = {
    "name" => "locations.name",
    "machine_count" => "locations.machine_count DESC, locations.name",
    "fave_count" => "locations.fave_count DESC, locations.name",
    "date_last_updated" => "locations.date_last_updated DESC NULLS LAST, locations.name"
  }.freeze
  LIST_SORT_LABELS = {
    "near" => "Near",
    "name" => "A-Z",
    "machine_count" => "# of Machines",
    "fave_count" => "Most Saved",
    "date_last_updated" => "Last Updated"
  }.freeze

  def self.list_order(sort)
    Arel.sql(LIST_SORTS.fetch(sort.to_s, LIST_SORTS["name"]))
  end

  # The stats queries return hashes so they can be cached: a cached relation re-runs its query,
  # and cached records gain a null for every unselected column
  def self.biggest(limit)
    select(:id, :name, :city, :state, :country, :machine_count).order(machine_count: :desc).limit(limit).as_json
  end

  def self.top_cities(limit)
    select(:city, :state, :country, "COUNT(*) AS location_count").group(:city, :state, :country).order(location_count: :desc).limit(limit).as_json
  end

  def self.top_cities_by_machine(limit)
    joins(:location_machine_xrefs).select(:city, :state, :country, "COUNT(*) AS machines_count").group(:city, :state, :country).order(machines_count: :desc).limit(limit).as_json
  end

  def self.most_saved(limit)
    where("fave_count > 0").select(:id, :name, :city, :state, :country, :fave_count).order(list_order("fave_count")).limit(limit).as_json
  end

  validates_presence_of :name, :street, :city, :country
  validates :phone, phone: { possible: true, allow_blank: true, message: "Phone format not valid." }
  validates :website, format: { with: %r{\Ahttps?://.*\z}m, message: "must begin with http:// or https://" }, if: :website?
  validates :name, :street, :city, format: { with: /\A\S.*\z/m, message: "Can't start with a blank" }
  validates :lat, :lon, presence: { message: "Latitude/Longitude failed to generate. Please double check address and try again, or manually enter the lat/lon" }
  validates :all_ages, inclusion: { in: ALL_AGES_VALUES }, allow_blank: true
  validates :payment_type, inclusion: { in: PAYMENT_TYPE_VALUES }, allow_blank: true

  belongs_to :location_type, optional: true
  belongs_to :zone, optional: true
  belongs_to :region, optional: true
  belongs_to :operator, optional: true
  belongs_to :last_updated_by_user, class_name: "User", foreign_key: "last_updated_by_user_id", optional: true
  has_many :events
  has_many :location_machine_xrefs
  has_many :location_picture_xrefs
  has_many :machines, through: :location_machine_xrefs

  geocoded_by :full_street_address, latitude: :lat, longitude: :lon
  before_validation :geocode, unless: :skip_geocoding?
  strip_attributes

  MAP_SCALE = 0.75
  AUTOCOMPLETE_LIMIT = 50

  scope :region, lambda { |name|
    r = Region.find_by_name(name.downcase) || Region.where(name: "portland").first
    where(region_id: r.id)
  }
  scope :by_type_id, ->(id) {
    where(location_type_id: Array(id).map(&:to_i))
  }
  scope :by_location_id, ->(id) { where(id: Array(id).map(&:to_i)) }
  scope :by_operator_id, ->(id) { where(operator_id: Array(id).map(&:to_i)) }
  scope :by_zone_id, ->(id) { where(zone_id: Array(id).map(&:to_i)) }
  scope :by_city_id, ->(city) { where(city: city) }
  scope :by_state_id, ->(state) { where(state: Array(state)) }
  scope :by_country, ->(country) { where(country: Array(country)) }
  scope :by_city_name, ->(city) { where(city: city) }
  scope :by_city_no_state, ->(city) { where(city: city).where(state: nil) }
  scope :by_state_name, ->(state) { where(state: Array(state)) }
  # Ranks exact phrase matches first, then names starting with the term.
  scope :autocomplete_by_name, lambda { |term|
    term = term.to_s
    matching_words(:name, term)
      .order(Arel.sql(sanitize_sql_array([ "clean_items(name) ilike '%' || clean_items(?) || '%' desc, clean_items(name) ilike clean_items(?) || '%' desc, name, id", term, term ])))
      .limit(AUTOCOMPLETE_LIMIT)
  }
  scope :by_location_name, ->(name) { matching_words(:name, name) }
  scope :by_ipdb_id, lambda { |id|
    machine_ids = Machine.where(ipdb_id: Array(id).map(&:to_i)).select(:id)
    where(id: LocationMachineXref.where(machine_id: machine_ids).select(:location_id))
  }
  scope :by_opdb_id, lambda { |id|
    machine_ids = Machine.where(opdb_id: Array(id)).select(:id)
    where(id: LocationMachineXref.where(machine_id: machine_ids).select(:location_id))
  }
  scope :by_machine_id, lambda { |id|
    input_ids = Array(id).map(&:to_i)
    group_ids = Machine.where(id: input_ids).where.not(machine_group_id: nil).pluck(:machine_group_id).uniq
    machine_ids = group_ids.any? \
      ? Machine.where(machine_group_id: group_ids).or(Machine.where(id: input_ids, machine_group_id: nil)).pluck(:id)
      : input_ids
    joins(:location_machine_xrefs).where("location_machine_xrefs.machine_id in (?)", machine_ids)
  }
  scope :by_machine_group_id, lambda { |id|
    machine_ids = Machine.where(machine_group_id: Array(id).map(&:to_i)).select(:id)
    where(id: LocationMachineXref.where(machine_id: machine_ids).select(:location_id))
  }
  scope :by_machine_single_id, lambda { |id|
    where(id: LocationMachineXref.where(machine_id: Array(id).map(&:to_i)).select(:location_id))
  }
  scope :by_machine_id_ic, lambda { |id|
    input_ids = Array(id).map(&:to_i)
    group_ids = Machine.where(id: input_ids).where.not(machine_group_id: nil).pluck(:machine_group_id).uniq
    machine_ids = group_ids.any? \
      ? Machine.where(machine_group_id: group_ids).or(Machine.where(id: input_ids, machine_group_id: nil)).pluck(:id)
      : input_ids
    joins(:location_machine_xrefs).where("location_machine_xrefs.machine_id in (?) and location_machine_xrefs.ic_enabled = true", machine_ids)
  }
  scope :by_machine_single_id_ic, lambda { |id|
    where(id: LocationMachineXref.where(machine_id: Array(id).map(&:to_i), ic_enabled: true).select(:location_id))
  }
  scope :by_machine_year, lambda { |id|
    machine_ids = Machine.where(year: Array(id).map(&:to_i)).select(:id)
    where(id: LocationMachineXref.where(machine_id: machine_ids).select(:location_id))
  }
  scope :by_machine_year_gte, lambda { |year|
    machine_ids = Machine.where("year >= ?", year.to_i).select(:id)
    where(id: LocationMachineXref.where(machine_id: machine_ids).select(:location_id))
  }
  scope :by_machine_year_lte, lambda { |year|
    machine_ids = Machine.where("year <= ?", year.to_i).select(:id)
    where(id: LocationMachineXref.where(machine_id: machine_ids).select(:location_id))
  }
  scope :by_machine_name, lambda { |name|
    machine = Machine.find_by_name(name)
    return Location.default_scoped.none if machine.nil?

    machine_ids = machine.machine_group_id \
      ? Machine.where(machine_group_id: machine.machine_group_id).pluck(:id) \
      : [ machine.id ]
    joins(:location_machine_xrefs).where("location_machine_xrefs.machine_id in (?)", machine_ids)
  }

  scope :by_at_least_n_machines, ->(machine_count) { where("machine_count >= ?", machine_count.to_i) }

  scope :by_at_least_n_machines_city, ->(machine_count) { where("machine_count >= ?", machine_count.to_i) }

  scope :by_at_least_n_machines_name, ->(machine_count) { where("machine_count >= ?", machine_count.to_i) }

  scope :by_at_least_n_machines_type, ->(machine_count) { where("machine_count >= ?", machine_count.to_i) }

  scope :by_at_least_n_machines_zone, ->(machine_count) { where("machine_count >= ?", machine_count.to_i) }

  scope :by_center_point_and_ne_boundary, lambda { |boundaries|
    boundary_lat_lons = boundaries.split(",").collect(&:to_f)
    distance = Geocoder::Calculations.distance_between([ boundary_lat_lons[1], boundary_lat_lons[0] ], [ boundary_lat_lons[3], boundary_lat_lons[2] ])
    box = Geocoder::Calculations.bounding_box([ boundary_lat_lons[1], boundary_lat_lons[0] ], distance * MAP_SCALE)
    Location.within_bounding_box(box)
  }
  scope :by_is_stern_army, ->(_non_blank_param) { where(is_stern_army: true) }
  scope :by_ic_active, ->(_non_blank_param) { where(ic_active: true) }
  scope :by_all_ages, ->(value) { where(all_ages: (Array(value) + [ "At Times" ]).uniq) }
  scope :by_payment_type, ->(value) { where(payment_type: value) }
  scope :regionless_only, ->(_non_blank_param) { where(region_id: nil) }
  scope :zoneless, -> { where(zone_id: nil) }
  scope :user_faved, lambda { |user_id|
    where(id: UserFaveLocation.where(user_id: user_id).select(:location_id))
  }
  scope :not_in_life_list, lambda { |user_id|
    played_machine_ids = UserMachineXref.where(user_id: user_id).select(:machine_id)
    where(id: LocationMachineXref.where.not(machine_id: played_machine_ids).select(:location_id))
  }
  scope :manufacturer, lambda { |manufacturer|
    where(id: Location.joins(:machines).where(machines: { manufacturer: Array(manufacturer) }).select("locations.id"))
  }
  scope :by_machine_type, lambda { |machine_type|
    where(id: Location.joins(:machines).where(machines: { machine_type: Array(machine_type) }).select("locations.id"))
  }
  scope :by_machine_display, lambda { |machine_display|
    where(id: Location.joins(:machines).where(machines: { machine_display: Array(machine_display) }).select("locations.id"))
  }

  before_destroy do |record|
    Event.where(location_id: record.id).destroy_all
    LocationPictureXref.where(location_id: record.id).destroy_all
    lmxs_to_delete = LocationMachineXref.unscoped.where(location_id: record.id)
    lmxs_to_delete.each do |lmx|
      lmx.destroy(force: true)
    end
    UserFaveLocation.where(location_id: record.id).destroy_all

    UserSubmission.create(region_id: region&.id, location: self, submission_type: UserSubmission::DELETE_LOCATION_TYPE, submission: "Deleted #{name} (#{id})")
  end

  def skip_geocoding?
    ENV["SKIP_GEOCODE"] || (lat && lon)
  end

  def user_fave?(user_id)
    UserFaveLocation.where(user_id: user_id, location_id: id).any?
  end

  def display_all_ages?
    all_ages.present? && all_ages != NOT_VALUE
  end

  def display_payment_type?
    payment_type.present? && payment_type != NOT_VALUE
  end

  def num_machines
    machine_count
  end

  def lpx_count
    location_picture_xrefs.size
  end

  def upcoming_events_count
    events.upcoming.count
  end

  def machine_names
    machines.sort_by(&:massaged_name).map(&:name_and_year)
  end

  def machine_names_first
    machines.take(5).sort_by(&:massaged_name).map(&:name_and_year)
  end

  def machine_names_first_no_year
    machines.take(5).sort_by(&:massaged_name).map(&:massaged_name)
  end

  def machine_ids
    machines.sort_by(&:massaged_name).map(&:id)
  end

  def full_street_address
    [ street, city, state, zip ].compact_blank.join(", ")
  end

  # returns "city, state" if state is available otherwise just city
  def city_and_state
    state_str = ", #{state}" unless state.blank?
    "#{city}#{state_str}"
  end

  def massaged_name
    name.sub(/^the /i, "")
  end

  def update_description(new_description)
    unchanged = new_description.gsub("\r\n", "\n") == description.to_s.gsub("\r\n", "\n")

    if new_description.match?(%r{http(s?)://})
      @validation_errors.push("Location descriptions cannot include http. Please try again. ")
    elsif !unchanged && TextLengthValidator.too_long?(new_description, MAX_DESCRIPTION_LENGTH)
      @validation_errors.push("Location description is too long (maximum is #{MAX_DESCRIPTION_LENGTH} characters)")
    else
      self.description = new_description
      @updates.push("Changed location description to " + description)
    end
  end

  def update_phone(new_phone)
    old_phone = phone
    if new_phone && !new_phone.blank?
      self.phone = new_phone.empty? ? "empty" : new_phone

      if valid?
        @updates.push("Changed phone # to " + phone)
      else
        self.phone = old_phone
        @validation_errors.push("Invalid phone format.")
      end
    elsif new_phone&.blank?
      self.phone = nil
    end
  end

  def update_website(new_website)
    old_website = website
    if new_website && !new_website.blank?
      self.website = new_website

      if valid?
        @updates.push("Changed website to " + website)
      else
        self.website = old_website
        @validation_errors.push("Website must begin with http:// or https://")
      end
    elsif new_website&.blank?
      self.website = nil
    end
  end

  def update_operator(operator_id)
    @updates.push("Changed operator to #{!operator_id.blank? ? Operator.find(operator_id).name : 'BLANK'}")
    self.operator_id = operator_id
  end

  def update_location_type(location_type_id)
    @updates.push("Changed location type to #{!location_type_id.blank? ? LocationType.find(location_type_id).name : 'BLANK'}")
    self.location_type_id = location_type_id
  end

  def update_all_ages(new_all_ages)
    @updates.push("Changed all ages status to #{new_all_ages.presence || 'BLANK'}")
    self.all_ages = new_all_ages
  end

  def update_payment_type(new_payment_type)
    @updates.push("Changed payment type to #{new_payment_type.presence || 'BLANK'}")
    self.payment_type = new_payment_type
  end

  def update_metadata(user, options = {})
    @updates = []
    @validation_errors = []

    update_description(options[:description]) if options[:description]
    update_phone(options[:phone]) if options[:phone]
    update_website(options[:website]) if options[:website]
    update_operator(options[:operator_id]) if options[:operator_id]
    update_location_type(options[:location_type_id]) if options[:location_type_id]
    update_all_ages(options[:all_ages]) if options[:all_ages]
    update_payment_type(options[:payment_type]) if options[:payment_type]

    @validation_errors.push("Invalid") unless valid?

    if save && errors.count.zero? && @validation_errors.empty?
      self.date_last_updated = Date.today
      self.last_updated_by_user_id = user&.id
      save

      UserSubmission.create(region_id: region&.id, location: self, location_name: name, submission_type: UserSubmission::LOCATION_METADATA_TYPE, submission: @updates.join("\n") + " to #{name}", user_id: user&.id)
      self.users_count = UserSubmission.where(location_id: self.id).count("DISTINCT user_id")
      save(validate: false)

      [ self, "location" ]
    else
      [ (@validation_errors + errors.full_messages).uniq, "errors" ]
    end
  end

  def name_and_city
    name + " (" + city + ")"
  end

  def last_updated_by_username
    last_updated_by_user&.username
  end

  def last_updated_by_operator_id
    last_updated_by_user&.operator_id
  end

  def last_updated_by_admin_title
    last_updated_by_user&.admin_title
  end

  def last_updated_by_contributor_rank
    last_updated_by_user&.contributor_rank
  end

  def last_updated_by_flag
    last_updated_by_user&.flag
  end

  def last_updated_by_user_deleted
    last_updated_by_user_id.present? && last_updated_by_user.blank?
  end

  def operator_has_email
    operator&.email.blank? ? false : true
  end

  def operator_website
    operator&.website
  end

  def operator_email_opt_in
    return unless operator
    operator.email if operator.email_opt_in? && operator.email.present?
  end

  def operator_phone_opt_in
    return unless operator
    operator.phone if operator.phone_opt_in? && operator.phone.present?
  end

  def confirm(user)
    recent_confirm = UserSubmission.where(submission_type: "confirm_location", location: self, user_id: user&.id).order(created_at: :desc).pluck(:created_at).first

    recent_add_remove = UserSubmission.where(submission_type: %w[new_lmx remove_machine], location: self).order(created_at: :desc).pluck(:created_at).first

    self.date_last_updated = Date.today
    self.last_updated_by_user = user

    if recent_confirm.blank? ||
       (recent_add_remove.present? && recent_confirm < recent_add_remove) ||
       recent_confirm < 7.days.ago.beginning_of_day

      submission = "#{user ? user.username : 'Someone'} confirmed the lineup at #{name} in #{city}"

      UserSubmission.create(user_name: user&.username, location_name: name, city_name: city, lat: lat, lon: lon, region_id: region&.id, location: self, submission_type: UserSubmission::CONFIRM_LOCATION_TYPE, submission: submission, user: user)
      Rails.logger.info "USER SUBMISSION USER ID #{user&.id} #{submission}"
      self.users_count = UserSubmission.where(location_id: self.id).count("DISTINCT user_id")
    end

    save(validate: false)
  end
end
