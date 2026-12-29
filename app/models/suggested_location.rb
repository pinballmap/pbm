require "uri"

class SuggestedLocation < ApplicationRecord
  has_paper_trail
  validates_presence_of :name, :street, :machines, on: :create
  validates_presence_of :name, :street, :city, on: :update

  # The limit of these columns in locations
  MAX_FIELD_LENGTH = 255
  validates :name, :street, :city, :state, :zip, :country, :phone, :website, :place_id, text_length: { maximum: MAX_FIELD_LENGTH }
  validates :comments, text_length: { maximum: Location::MAX_DESCRIPTION_LENGTH }

  validates :website, format: { with: %r{\Ahttps?://.*\z}m, message: "must begin with http:// or https://" }, if: :website?, on: :update
  validates :name, :street, :city, format: { with: /\A\S.*\z/m, message: "Can't start with a blank" }, on: :update
  validates :lat, :lon, presence: { message: "Latitude/Longitude failed to generate. Please double check address and try again, or manually enter the lat/lon" }, on: :update
  validates :all_ages, inclusion: { in: Location::ALL_AGES_VALUES }, allow_blank: true
  validates :payment_type, inclusion: { in: Location::PAYMENT_TYPE_VALUES }, allow_blank: true

  belongs_to :region, optional: true
  belongs_to :operator, optional: true
  belongs_to :zone, optional: true
  belongs_to :location_type, optional: true

  geocoded_by :full_street_address, latitude: :lat, longitude: :lon
  before_validation :geocode, unless: :skip_geocoding?
  strip_attributes

  after_create :massage_fields, :generate_notes

  # Many countries put the number after a comma ("Via Torino, 40, 20123 Milano MI, Italy")
  def self.street_from(formatted_address, street_number)
    parts = formatted_address.split(",").map(&:strip)
    number = street_number.to_s[/\d+/]
    number_index = number && parts.index { |part| part.scan(/\d+/).include?(number) }
    parts[0..(number_index || 0)].join(", ")
  end

  def massage_fields
    self.country = "US" if country.blank?
    self.website = "http://#{website}" if website && !website.blank? && website !~ /\A#{URI::DEFAULT_PARSER.make_regexp(%w[http https])}\z/

    save
  end

  def generate_notes
    duplicate_found = Location.where([ "name = ? and city = ? and zip = ?", name, city, zip ]).first
    if duplicate_found
      self.admin_notes = "Possible duplicate, please check;"
    end

    if location_type_id.blank?
      if admin_notes.blank?
        self.admin_notes = "No location type, please add;"
      else
        self.admin_notes += " No location type, please add;"
      end
    end

    if place_id.blank?
      if admin_notes.blank?
        self.admin_notes = "Missing place_id, please add - https://developers.google.com/maps/documentation/javascript/examples/places-placeid-finder"
      else
        self.admin_notes += " Missing place_id, please add - https://developers.google.com/maps/documentation/javascript/examples/places-placeid-finder"
      end
    end
    save
  end

  def skip_geocoding?
    address_incomplete? || ENV["SKIP_GEOCODE"] || (lat && lon)
  end

  def address_incomplete?
    street.nil? || city.nil?
  end

  def full_street_address
    [ street, city, state, zip ].compact.join(", ")
  end

  def convert_to_location(user_email)
    errors.add(:base, "Country is a required field for conversion.") if country.blank?
    errors.add(:base, "Phone format not valid. Try adding the country code.") if !phone.blank? && (Phonelib.invalid? phone)
    errors.add(:base, "Location type is a required field for conversion.") if location_type_id.blank?

    return if errors.any?

    location = Location.create(name: name, street: street, city: city, state: state, zip: zip, country: country, phone: phone, lat: lat, lon: lon, website: website, description: comments, region_id: region_id, location_type_id: location_type_id, operator_id: operator_id, zone_id: zone_id, last_updated_by_user_id: user_id, place_id: place_id, all_ages: all_ages, payment_type: payment_type)

    if !location.valid?
      errors.add(:base, location.errors.first)
    else
      user = User.find_by_id(user_id)
      submission = "New location added: #{location.name} in #{location.city}#{user.nil? ? '' : ' by ' + user.username}"

      UserSubmission.create(user_name: user&.username, region_id: location.region_id, submission_type: UserSubmission::ADD_LOCATION_TYPE, submission: submission, user_id: user&.id, location_name: location.name, city_name: location.city, lat: location.lat, lon: location.lon, location: location)

      User.increment_counter(:num_locations_added, user&.id)

      location.users_count = UserSubmission.where(location_id: location.id).count("DISTINCT user_id")
      location.save(validate: false)

      if !machines&.start_with?("[")
        machines.tr!("[", "(")
        machines.tr!("]", ")")
        machines.gsub!(/ - /, ", ")

        machines.split(/([^,]*,[^,]*,)/).each do |machine_info|
          next if machine_info.blank?

          machine_info.strip!

          matches = machine_info.match(/.*\((.*), (.*)\)/i)

          next if matches.nil?

          manufacturer, year = matches.captures

          machine_info.slice!(machine_info.rindex(manufacturer), manufacturer.size)
          machine_info.slice!(machine_info.rindex(year), year.size)
          machine_info.sub!(" (, ),", "")

          name = machine_info

          name.strip!
          manufacturer.strip!
          year.strip!

          machine = Machine.find_by(name: name, year: year, manufacturer: manufacturer)

          LocationMachineXref.create(location_id: location.id, machine_id: machine.id, user_id: user_id) unless machine.nil?
        end
      else
        machine_ids = machines.gsub(/[\[\]" ]/, "").split(",").map(&:to_i)
        machine_ids&.each do |machine_id|
          machine = Machine.find_by(id: machine_id)
          LocationMachineXref.create(location_id: location.id, machine_id: machine.id, user_id: user_id) unless machine.nil?
        end
      end

      delete

      sql = <<HERE
insert into versions values (
  nextval('versions_id_seq'),
  'Location',
  :location_id,
  'converted from suggested location',
  :user_email,
  NULL,
  now(),
  NULL,
  NULL
)
HERE
      sanitized_sql = ActiveRecord::Base.sanitize_sql_array([ sql, { location_id: location.id, user_email: user_email } ])
      ActiveRecord::Base.connection.execute(sanitized_sql)
    end
  end
end
