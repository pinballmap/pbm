class MachineScoreXref < ApplicationRecord
  MAX_HISTORY_SIZE_TO_DISPLAY = 10

  has_paper_trail

  include ActionView::Helpers::NumberHelper
  belongs_to :user, optional: true
  belongs_to :location_machine_xref, optional: true, touch: true
  belongs_to :machine, optional: true
  has_one :location, through: :location_machine_xref
  strip_attributes

  scope :zone_id, lambda { |id|
    joins(:location_machine_xref).joins(:location).where("
      locations.zone_id = ?
    ", id)
  }

  scope :region, lambda { |name|
    r = Region.find_by_name(name.downcase)
    joins(:location_machine_xref).joins(:location).where("
      location_machine_xrefs.id = machine_score_xrefs.location_machine_xref_id
      and locations.id = location_machine_xrefs.location_id
      and locations.region_id = ?
    ", r.id)
  }

  scope :limited, -> { limit(MachineScoreXref::MAX_HISTORY_SIZE_TO_DISPLAY) }

  def update(options = {})
    if options[:score] && !options[:score].blank? && (score != options[:score])
      self.score = options[:score]

      save
    end
  end

  def update_score_and_submission(new_score)
    update(score: new_score)

    us = UserSubmission.find_by(machine_score_xref_id: id)
    return unless us

    formatted_score = number_with_precision(score, precision: 0, delimiter: ",")
    us.update(high_score: score, submission: us.submission&.sub(/added a high score of [\d,]+/, "added a high score of #{formatted_score}"))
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

  def create_user_submission
    user_info = user ? user.username : "UNKNOWN USER"

    if location
      submission = "#{user_info} added a high score of #{number_with_precision(score, precision: 0, delimiter: ',')} on #{machine.name_and_year} at #{location.name} in #{location.city}"
      UserSubmission.create(user_name: user.username, machine_name: machine.name_and_year, location_name: location.name, city_name: location.city, high_score: score, lat: location.lat, lon: location.lon, region_id: location.region_id, location: location, machine: machine, submission_type: UserSubmission::NEW_SCORE_TYPE, submission: submission, user: user, machine_score_xref_id: id)
      location.users_count = UserSubmission.where(location_id: location.id).count("DISTINCT user_id")
      location.save(validate: false)
    else
      submission = "#{user_info} added a high score of #{number_with_precision(score, precision: 0, delimiter: ',')} on #{machine.name_and_year}"
      UserSubmission.create(user_name: user.username, machine_name: machine.name_and_year, high_score: score, machine: machine, submission_type: UserSubmission::NEW_SCORE_TYPE, submission: submission, user: user, machine_score_xref_id: id)
    end

    Rails.logger.info "USER SUBMISSION USER ID #{user&.id} #{submission}"
    User.increment_counter(:num_msx_scores_added, user&.id)
  end
end
