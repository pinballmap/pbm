class MachineCondition < ApplicationRecord
  MAX_HISTORY_SIZE_TO_DISPLAY = 8
  MAX_COMMENT_LENGTH = 2000
  COMMENT_TOO_LONG_MSG = "Comment is too long (maximum is #{MAX_COMMENT_LENGTH} characters)".freeze

  has_paper_trail

  belongs_to :user, optional: true
  belongs_to :location_machine_xref, optional: true, touch: true
  has_one :location, through: :location_machine_xref
  has_one :machine, through: :location_machine_xref
  strip_attributes

  validates :comment, text_length: { maximum: MAX_COMMENT_LENGTH }

  def self.comment_too_long?(comment)
    TextLengthValidator.too_long?(comment, MAX_COMMENT_LENGTH)
  end

  after_create :create_user_submission

  scope :limited, -> { order("created_at DESC").limit(MachineCondition::MAX_HISTORY_SIZE_TO_DISPLAY) }

  def update(options = {})
    if options[:comment] && !options[:comment].blank? && (comment != options[:comment])
      self.comment = options[:comment]

      save
    end
  end

  def create_user_submission
    user_info = user ? user.username : "UNKNOWN USER"
    submission = "#{user_info} commented on #{machine.name_and_year} at #{location.name} in #{location.city}. They said: #{comment}"

    UserSubmission.create(user_name: user&.username, machine_name: machine.name_and_year, location_name: location.name, city_name: location.city, comment: comment, lat: location.lat, lon: location.lon, region_id: location.region_id, location: location, machine: machine, submission_type: UserSubmission::NEW_CONDITION_TYPE, submission: submission, user: user, machine_condition_id: id)
    Rails.logger.info "USER SUBMISSION USER ID #{user&.id} #{submission}"
    User.increment_counter(:num_lmx_comments_left, user&.id)
    location.users_count = UserSubmission.where(location_id: location.id).count("DISTINCT user_id")
    location.save(validate: false)
  end

  def username
    user&.username
  end

  def operator_id
    user&.operator_id
  end

  def admin_title
    user&.admin_title
  end

  def contributor_rank
    user&.contributor_rank
  end

  def flag
    user&.flag
  end

  def user_deleted
    user_id.present? && user.blank?
  end

  def as_json(options = {})
    options[:methods] = %i[ username operator_id admin_title contributor_rank flag user_deleted ]
    super
  end
end
