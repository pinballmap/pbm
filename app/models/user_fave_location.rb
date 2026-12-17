class UserFaveLocation < ApplicationRecord
  belongs_to :location, counter_cache: :fave_count
  belongs_to :user

  def rails_admin_default_object_label_method; end
end
