class User < ApplicationRecord
  include ActionView::Helpers::NumberHelper
  has_secure_token :authentication_token

  belongs_to :region, optional: true
  belongs_to :operator, optional: true
  has_many :location_machine_xrefs
  has_many :machine_score_xrefs
  has_many :location_picture_xrefs
  has_many :user_submissions
  has_many :user_fave_locations
  has_many :user_machine_xrefs
  has_many :api_tokens

  validates :username, presence: true, uniqueness: { case_sensitive: false }

  validates_format_of :username, with: /\A[a-zA-Z0-9_\.]*\z/, multiline: true
  validates :username, length: { maximum: 20 }
  validates :flag, inclusion: { in: Flag.valid_flags, allow_blank: true, message: "Country ISO not valid." }

  strip_attributes only: %i[username password]

  validate :validate_username

  devise :database_authenticatable, :confirmable, :registerable, :recoverable, :rememberable, :validatable, authentication_keys: [ :login ], confirmation_keys: [ :login ]

  before_destroy :disable_api_tokens

  scope :admins, -> { where("region_id is not null") }
  scope :non_admins, -> { where("region_id is null") }

  attr_accessor :login

  def self.top_by_submission_count(limit)
    fields = %i[id username user_submissions_count]
    where("user_submissions_count > 0").select(fields).order(user_submissions_count: :desc).limit(limit).as_json(only: fields)
  end

  def role_symbols
    roles = []
    roles << :admin if region_id
    roles << :site_admin if region_id == Region.find_by_name("portland").id

    roles
  end

  def admin?
    region_id.present?
  end

  def validate_username
    return unless User.where(email: username).exists?

    errors.add(:username, :invalid)
  end

  def send_devise_notification(notification, *args)
    devise_mailer.send(notification, self, *args).deliver_later
  end

  def self.find_for_database_authentication(warden_conditions)
    conditions = warden_conditions.dup
    login = conditions.delete(:login)

    if login
      where(conditions.to_hash).where([ "lower(username) = :value OR lower(email) = :value", { value: login.downcase } ]).first
    elsif conditions.key?(:username) || conditions.key?(:email)
      where(conditions.to_hash).first
    end
  end

  def self.find_first_by_auth_conditions(warden_conditions)
    conditions = warden_conditions.dup
    if (login = conditions.delete(:login))
      where(conditions).where([ "lower(username) = :value OR lower(email) = :value", { value: login.downcase } ]).first
    else
      if conditions[:username].nil?
        where(conditions).first
      else
        where(username: conditions[:username]).first
      end
    end
  end

  def active_for_authentication?
    super && !is_disabled?
  end

  def inactive_message
    is_disabled? ? :account_inactive : super
  end

  def name
    username
  end

  def num_locations_edited
    unique_edited_location_ids = edited_location_submissions.map(&:location_id).uniq!

    unique_edited_location_ids ? unique_edited_location_ids.size : 0
  end

  def profile_list_of_high_scores
    high_score_hash = {}

    UserSubmission
      .where(user: self, submission_type: UserSubmission::NEW_SCORE_TYPE, deleted_at: nil)
      .order(created_at: "DESC")
      .limit(50)
      .pluck(:submission, :created_at)
      .each do |submission_text, created_at|
        next unless submission_text =~ /added a high score of (.*) on (.*) at (.*)$/i

        score, machine_name, location_name = $1, $2, $3

        next if high_score_hash[machine_name] && high_score_hash[machine_name][2].delete(",").to_i >= score.delete(",").to_i

        high_score_hash[machine_name] = [ location_name, machine_name, number_with_precision(score, precision: 0, delimiter: ","), created_at.strftime("%b %d, %Y") ]
      end

    high_score_hash.values
  end

  def profile_list_of_highest_scores
    MachineScoreXref
      .where(user: self)
      .where.not(machine_id: nil)
      .joins(:machine)
      .select("DISTINCT ON (machines.name, machine_id) machine_score_xrefs.*")
      .order("machines.name, machine_id, score DESC")
  end

  def profile_list_of_machine_scores(machine_id)
    MachineScoreXref
      .where(user: self)
      .where(machine_id: machine_id)
      .order("score DESC")
      .pluck(:score)
  end

  def profile_average_machine_score(machine_id)
    MachineScoreXref
      .where(user: self)
      .where(machine_id: machine_id)
      .average(:score).round
  end

  def profile_machine_score_count(machine_id)
    MachineScoreXref
      .where(user: self)
      .where(machine_id: machine_id)
      .count
  end

  def num_life_list_machines
    user_machine_xrefs.count
  end

  def life_list_machine_ids
    user_machine_xrefs.pluck(:machine_id)
  end

  def profile_life_list_stats(machine_id: nil)
    life_list = UserMachineXref
      .where(user: self)
      .joins(:machine)
      .select("user_machine_xrefs.id AS umx_id, user_machine_xrefs.machine_id, machines.name AS machine_name, machines.year AS machine_year, machines.manufacturer AS machine_manufacturer")
      .order("machines.name")
    life_list = life_list.where(machine_id: machine_id) if machine_id

    user_scores = MachineScoreXref
      .where(user: self)
      .where.not(score: nil)
      .order(score: :desc, id: :asc)
    user_scores = user_scores.where(machine_id: machine_id) if machine_id
    scores_by_machine = user_scores.group_by(&:machine_id)

    life_list.map do |entry|
      score_records = scores_by_machine[entry.machine_id] || []
      scores = score_records.map(&:score)
      result = {
        umx_id: entry.umx_id,
        machine_id: entry.machine_id,
        machine_name: entry.machine_name,
        machine_year_man: (entry.machine_year.blank? && entry.machine_manufacturer.blank? ? "" : "(#{[ entry.machine_manufacturer, entry.machine_year ].reject(&:blank?).join(', ')})")
      }
      if scores.any?
        result.merge!(
          average: (scores.sum.to_f / scores.size).round,
          count: scores.size,
          list: scores,
          scores: score_records.map { |msx| { id: msx.id, score: msx.score, created_at: msx.created_at } }
        )
      end
      result
    end
  end

  def profile_machine_scores_stats
    all_scores = MachineScoreXref
      .where(user: self)
      .where.not(machine_id: nil)
      .where.not(score: nil)
      .joins(:machine)
      .select("machine_score_xrefs.machine_id, machines.name AS machine_name, machine_score_xrefs.score")
      .order("machines.name, machine_score_xrefs.score DESC")

    all_scores.group_by(&:machine_id).map do |machine_id, records|
      scores = records.map(&:score)
      {
        machine_id: machine_id,
        machine_name: records.first.machine_name,
        average: (scores.sum.to_f / scores.size).round,
        count: scores.size,
        list: scores
      }
    end
  end

  def profile_list_of_edited_locations
    UserSubmission
      .where(user: self)
      .where.not(location_id: nil)
      .where.not(location_name: nil)
      .order(created_at: "DESC")
      .limit(50)
      .pluck(:location_id, :location_name)
      .uniq(&:first)
  end

  def edited_location_submissions
    UserSubmission.where(deleted_at: nil).where(
      "location_id is not null and user_id = ? and submission_type in (?,?,?,?,?,?,?,?,?)",
      id,
      UserSubmission::NEW_CONDITION_TYPE,
      UserSubmission::LOCATION_METADATA_TYPE,
      UserSubmission::NEW_LMX_TYPE,
      UserSubmission::REMOVE_MACHINE_TYPE,
      UserSubmission::NEW_SCORE_TYPE,
      UserSubmission::CONFIRM_LOCATION_TYPE,
      UserSubmission::IC_TOGGLE_TYPE,
      UserSubmission::NEW_PICTURE_TYPE,
      UserSubmission::ADD_LOCATION_TYPE
    ).order("created_at desc")
  end

  def list_fave_locations
    user_fave_locations.includes([ :location ])
  end

  def num_total_submissions
    user_submissions_count
  end

  def operator_name
    Operator.where(id: operator_id).pluck(:name).first
  end

  # legacy for old versions of app
  def contributor_rank_int
    case user_submissions_count
    when 0...50
      nil
    when 50...250
      5
    when 250...500
      4
    when 500...Float::INFINITY
      3
    end
  end

  # legacy for old versions of app
  def admin_rank_int
    if region_id == 1 || username == "pbm"
      1
    elsif !region_id.blank?
      2
    end
  end

  def as_json(options = {})
    super({ only: [ :id ] }.merge(options))
  end

  def self.send_reset_password_instructions(attributes = {})
    recoverable = find_recoverable_or_initialize_with_errors(reset_password_keys, attributes, :not_found)
    recoverable.send_reset_password_instructions if recoverable.persisted?
    recoverable
  end

  def self.find_recoverable_or_initialize_with_errors(required_attributes, attributes, error = :invalid)
    (case_insensitive_keys || []).each { |k| attributes[k].try(:downcase!) }

    attributes = attributes.slice(*required_attributes)
    attributes.delete_if { |_key, value| value.blank? }

    if attributes.key?(:login)
      login = attributes.delete(:login)
      record = find_record(login)
    else
      record = where(attributes).first
    end

    unless record
      record = new

      required_attributes.each do |key|
        value = attributes[key]
        record.send("#{key}=", value)
        record.errors.add(key, value.present? ? error : :blank)
      end
    end
    record
  end

  def self.find_record(login)
    where([ "lower(username) = :value OR lower(email) = :value", { value: login.downcase } ]).first
  end

  private

  def disable_api_tokens
    api_tokens.where(disabled_at: nil).find_each(&:disable_for_account_deletion!)
  end
end
