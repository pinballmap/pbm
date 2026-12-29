require 'spec_helper'

describe Location do
  before(:each) do
    @l = FactoryBot.create(:location, name: 'quarterworld')
    @m1 = FactoryBot.create(:machine, id: 200, name: 'Sassy')
    @m2 = FactoryBot.create(:machine, id: 201, name: 'Cleo')
    @lmx1 = FactoryBot.create(:location_machine_xref, location: @l, machine: @m1, created_at: '2014-01-15 04:00:00')
    @lmx2 = FactoryBot.create(:location_machine_xref, location: @l, machine: @m2, created_at: '2014-01-15 05:00:00')
  end

  describe '#user_fave?' do
    it 'tells you if the location is a fave of the user passed in as a param' do
      user = FactoryBot.create(:user)
      location = FactoryBot.create(:location)
      other_location = FactoryBot.create(:location)

      FactoryBot.create(:user_fave_location, user: user, location: location)
      FactoryBot.create(:user_fave_location, location: other_location)

      expect(location.user_fave?(user.id)).to be_truthy
      expect(other_location.user_fave?(user.id)).to_not be_truthy
    end
  end

  describe 'respects user_faved scope' do
    it 'should filter to locations that the user has faved' do
      user = FactoryBot.create(:user)
      location = FactoryBot.create(:location)
      other_location = FactoryBot.create(:location)

      FactoryBot.create(:user_fave_location, user: user, location: location)
      FactoryBot.create(:user_fave_location, user: user, location: other_location)

      FactoryBot.create(:user_fave_location, location: location)

      expect(Location.user_faved(user.id)).to match_array([ location, other_location ])
    end
  end

  describe 'not_in_life_list scope' do
    before(:each) do
      @user = FactoryBot.create(:user)
      FactoryBot.create(:user_machine_xref, user: @user, machine: @m1)
    end

    it 'includes locations with at least one machine that is not in the life list' do
      played = FactoryBot.create(:location)
      FactoryBot.create(:location_machine_xref, location: played, machine: @m1)
      FactoryBot.create(:location, name: 'No machines')

      expect(Location.not_in_life_list(@user.id)).to match_array([ @l ])
    end

    it 'ignores removed machines' do
      @lmx2.update_column(:deleted_at, Time.current)

      expect(Location.not_in_life_list(@user.id)).to be_empty
    end

    it "ignores other users' life lists" do
      FactoryBot.create(:user_machine_xref, machine: @m2)

      expect(Location.not_in_life_list(@user.id)).to match_array([ @l ])
    end

    it 'includes every location with a machine when the life list is empty' do
      FactoryBot.create(:location, name: 'No machines')

      expect(Location.not_in_life_list(FactoryBot.create(:user).id)).to match_array([ @l ])
    end

    it 'combines with other machine filters' do
      expect(Location.by_machine_id(@m1.id).not_in_life_list(@user.id)).to match_array([ @l ])
      expect(Location.by_machine_id(FactoryBot.create(:machine).id).not_in_life_list(@user.id)).to be_empty
    end
  end

  describe 'validates phone' do
    it 'only allows valid formats' do
      [
        '503-796-9364',
        '(503) 796-9364',
        '+61 8 8952 2355',
        '+49-89-636-48018',
        '+47 930 48 892'
      ].each do |p|
        @l.phone = p
        expect { @l.save! }.to_not raise_error
      end

      @l.phone = 'ABC'

      expect { @l.save! }.to raise_error
    end
  end

  describe '#skip_geocoding?' do
    it 'respects lat/lon last updated status' do
      @l.last_updated_by_user_id = FactoryBot.create(:user, region_id: 1).id
      @l.lat = 1
      @l.lon = 1

      ENV['SKIP_GEOCODE'] = '0'
      expect(@l.skip_geocoding?).to be_truthy
      ENV['SKIP_GEOCODE'] = '1'
    end
  end

  describe '#before_destroy' do
    it 'should clean up location_machine_xrefs, events, location_picture_xrefs, user_fave_locations' do
      FactoryBot.create(:event, location: @l)
      FactoryBot.create(:location_picture_xref, location: @l, photo: nil)
      FactoryBot.create(:user_fave_location, location: @l)
      FactoryBot.create(:machine_score_xref, location: @l, score: 200, location_machine_xref: @lmx1, machine: @m1)

      @l.destroy

      expect(Event.all).to eq([])
      expect(LocationPictureXref.all).to eq([])
      expect(LocationMachineXref.all).to eq([])
      expect(MachineScoreXref.all).to_not eq([])
      expect(Location.all).to eq([])
      expect(UserFaveLocation.all).to eq([])
    end
  end

  describe 'website validation' do
    RSpec::Expectations.configuration.on_potential_false_positives = :nothing

    it 'should allow blank websites' do
      @l.update(website: '')
      expect { @l.save! }.to_not raise_error
    end
    it 'should not update location with websites that do not start with http:// or https://' do
      @l.update(website: 'lol.test')
      expect { @l.save! }.to raise_error

      @l.update(website: 'http://lol.test')
      expect { @l.save! }.to_not raise_error

      @l.update(website: 'https://lol.test')
      expect { @l.save! }.to_not raise_error
    end
  end

  describe '#location_machine_xrefs' do
    it 'should return all machines for this location' do
      expect(@l.location_machine_xrefs.order(:id)).to eq([ @lmx1, @lmx2 ])
    end
  end

  describe '#machine_names' do
    it 'should return all machine names for this location' do
      expect(@l.machine_names).to eq(%w[Cleo Sassy])
    end
  end

  describe '#machine_ids' do
    it 'should return all machine ids for this location' do
      expect(@l.machine_ids).to eq([ 201, 200 ])
    end
  end

  describe '#massaged_name' do
    it 'ignores "the" in names' do
      the_location = FactoryBot.create(:location, name: 'The Hilt')
      expect(the_location.massaged_name).to eq('Hilt')
    end
  end

  describe '#full_street_address' do
    it 'joins the address parts' do
      location = Location.new(street: '115 NW 5th Ave', city: 'Portland', state: 'OR', zip: '97209')
      expect(location.full_street_address).to eq('115 NW 5th Ave, Portland, OR, 97209')
    end

    it 'skips nil and blank parts' do
      location = Location.new(street: '1 Main St', city: 'Reykjavik', state: '', zip: nil)
      expect(location.full_street_address).to eq('1 Main St, Reykjavik')
    end
  end

  describe '#confirm' do
    it 'sets date_last_updated and last_updated_by_user_id' do
      user = FactoryBot.create(:user, username: 'ssw')

      @l.confirm(user)

      expect(@l.last_updated_by_user_id).to eq(user.id)
      expect(@l.date_last_updated).to eq(Date.today)
    end

    it 'auto-creates user submissions' do
      user = FactoryBot.create(:user, username: 'ssw')
      location = FactoryBot.create(:location, name: 'foo', city: 'Portland')

      location.confirm(user)

      submission = UserSubmission.last

      expect(submission.user).to eq(user)
      expect(submission.region).to eq(location.region)
      expect(submission.location).to eq(location)
      expect(submission.submission).to eq('ssw confirmed the lineup at foo in Portland')
      expect(submission.submission_type).to eq(UserSubmission::CONFIRM_LOCATION_TYPE)
    end

    it 'works with regionless locations' do
      user = FactoryBot.create(:user, username: 'ssw')
      regionless_location = FactoryBot.create(:location, name: 'foo', region: nil)

      regionless_location.confirm(user)

      submission = UserSubmission.last

      expect(submission.region).to eq(nil)
      expect(submission.submission_type).to eq(UserSubmission::CONFIRM_LOCATION_TYPE)
    end

    it 'does not create a new submission when the same user re-confirms too soon, but still updates last_updated_by_user_id and date_last_updated' do
      user = FactoryBot.create(:user, username: 'ssw')
      location = FactoryBot.create(:location, name: 'foo', city: 'Portland')

      location.confirm(user)
      submission_count_before = UserSubmission.count

      location.confirm(user)

      expect(UserSubmission.count).to eq(submission_count_before)
      expect(location.reload.last_updated_by_user_id).to eq(user.id)
      expect(location.date_last_updated).to eq(Date.today)
    end

    it 'creates a new submission when a different user confirms shortly after another user', :aggregate_failures do
      first_user = FactoryBot.create(:user, username: 'first')
      second_user = FactoryBot.create(:user, username: 'second')
      location = FactoryBot.create(:location, name: 'foo', city: 'Portland')

      location.confirm(first_user)
      submission_count_before = UserSubmission.count

      location.confirm(second_user)

      expect(UserSubmission.count).to eq(submission_count_before + 1)
      expect(location.reload.last_updated_by_user_id).to eq(second_user.id)
    end
  end

  describe '#num_machines' do
    it 'should send back a number indicating the number of machines at the location' do
      expect(@l.num_machines).to eq(2)
    end
  end

  describe 'by_location_name scope' do
    it 'should search on normal apostrophes and weird iOS ones' do
      clark_location = FactoryBot.create(:location, name: "Clark's Castle")
      clark_other_location = FactoryBot.create(:location, name: 'Clark’s Castle')

      expect(Location.by_location_name("Clark's")).to eq([ clark_location, clark_other_location ])
      expect(Location.by_location_name('Clark’s')).to eq([ clark_location, clark_other_location ])
    end
  end

  describe 'validates all_ages' do
    it 'only allows Yes, At Times, No, or blank' do
      [ 'Yes', 'At Times', 'No', '', nil ].each do |v|
        @l.all_ages = v
        expect { @l.save! }.to_not raise_error
      end

      @l.all_ages = 'Not All Ages'
      expect { @l.save! }.to raise_error
    end
  end

  describe 'validates payment_type' do
    it 'only allows Free Play, No, or blank' do
      [ 'Free Play', 'No', '', nil ].each do |v|
        @l.payment_type = v
        expect { @l.save! }.to_not raise_error
      end

      @l.payment_type = 'Per Game'
      expect { @l.save! }.to raise_error
    end
  end

  describe '#display_all_ages?' do
    it 'is true for Yes and At Times, false for blank or No' do
      expect(FactoryBot.build(:location, all_ages: 'Yes').display_all_ages?).to eq(true)
      expect(FactoryBot.build(:location, all_ages: 'At Times').display_all_ages?).to eq(true)
      expect(FactoryBot.build(:location, all_ages: 'No').display_all_ages?).to eq(false)
      expect(FactoryBot.build(:location, all_ages: nil).display_all_ages?).to eq(false)
    end
  end

  describe '#display_payment_type?' do
    it 'is true for Free Play, false for blank or No' do
      expect(FactoryBot.build(:location, payment_type: 'Free Play').display_payment_type?).to eq(true)
      expect(FactoryBot.build(:location, payment_type: 'No').display_payment_type?).to eq(false)
      expect(FactoryBot.build(:location, payment_type: nil).display_payment_type?).to eq(false)
    end
  end

  describe 'by_all_ages scope' do
    it 'includes At Times-tagged locations for a Yes filter' do
      yes_location = FactoryBot.create(:location, all_ages: 'Yes')
      at_times_location = FactoryBot.create(:location, all_ages: 'At Times')
      FactoryBot.create(:location, all_ages: nil)

      expect(Location.by_all_ages('Yes')).to include(yes_location, at_times_location)
    end
  end

  describe 'by_payment_type scope' do
    it 'matches only the exact payment type' do
      free_play_location = FactoryBot.create(:location, payment_type: 'Free Play')
      other_location = FactoryBot.create(:location)

      expect(Location.by_payment_type('Free Play')).to include(free_play_location)
      expect(Location.by_payment_type('Free Play')).to_not include(other_location)
    end
  end

  describe '#update_metadata' do
    it 'works with a regionless location' do
      regionless_location = FactoryBot.create(:location, name: 'REGIONLESS', region: nil)
      u = FactoryBot.create(:user, username: 'ssw', email: 'yeah@ok.test')
      regionless_location.update_metadata(u, description: 'foo')

      user_submission = UserSubmission.third

      expect(user_submission.user_id).to eq(u.id)
      expect(user_submission.submission).to eq('Changed location description to foo to REGIONLESS')
      expect(user_submission.location).to eq(regionless_location)
      expect(user_submission.region).to eq(nil)
    end

    it 'creates a user submission for updated metadata' do
      u = FactoryBot.create(:user, username: 'ssw', email: 'yeah@ok.test')
      @l.update_metadata(u, description: 'foo')

      user_submission = UserSubmission.third

      expect(user_submission.user_id).to eq(u.id)
      expect(user_submission.submission).to eq('Changed location description to foo to quarterworld')
      expect(user_submission.location).to eq(@l)
    end

    it 'creates a user submission for updated metadata -- no user sent' do
      @l.update_metadata(nil, description: 'foo')

      user_submission = UserSubmission.third

      expect(user_submission.user_id).to eq(nil)
      expect(user_submission.submission).to eq('Changed location description to foo to quarterworld')
    end

    it 'creates a user submission for updated metadata -- all fields' do
      u = FactoryBot.create(:user, username: 'ssw', email: 'yeah@ok.test')
      FactoryBot.create(:operator, id: 1, name: 'operator')
      FactoryBot.create(:location_type, id: 1, name: 'bar')

      @l.update_metadata(u, description: 'foo', phone: '(503) 796-9364', website: 'http://www.goo.com', operator_id: 1, location_type_id: 1)

      user_submission = UserSubmission.third

      expect(user_submission.user_id).to eq(u.id)
      expect(user_submission.submission).to eq(<<-HERE.strip)
Changed location description to foo
Changed phone # to (503) 796-9364
Changed website to http://www.goo.com
Changed operator to operator
Changed location type to bar to quarterworld
      HERE
    end

    it 'rejects a location description over 1000 characters' do
      u = FactoryBot.create(:user, username: 'ssw', email: 'yeah@ok.test')
      @l.update_metadata(u, description: 'original')

      values, type = @l.update_metadata(u, description: '1' * 1001)

      expect(type).to eq('errors')
      expect(values).to include('Location description is too long (maximum is 1000 characters)')
      expect(@l.reload.description).to eq('original')
    end

    it 'allows other updates when an old description is over the limit and unchanged' do
      u = FactoryBot.create(:user, username: 'ssw', email: 'yeah@ok.test')
      @l.update_column(:description, "1\n" * 600)

      _, type = @l.update_metadata(u, description: "1\r\n" * 600, all_ages: 'Yes')

      expect(type).to eq('location')
      expect(@l.reload.all_ages).to eq('Yes')
    end

    it 'updates all_ages and payment_type and records them in the submission' do
      u = FactoryBot.create(:user, username: 'ssw', email: 'yeah@ok.test')
      @l.update_metadata(u, all_ages: 'Yes', payment_type: 'Free Play')

      expect(@l.reload.all_ages).to eq('Yes')
      expect(@l.payment_type).to eq('Free Play')

      user_submission = UserSubmission.third
      expect(user_submission.submission).to eq(<<-HERE.strip)
Changed all ages status to Yes
Changed payment type to Free Play to quarterworld
      HERE
    end

    it 'rejects an invalid all_ages or payment_type value' do
      u = FactoryBot.create(:user, username: 'ssw', email: 'yeah@ok.test')
      values, message_type = @l.update_metadata(u, all_ages: 'Maybe')

      expect(message_type).to eq('errors')
      expect(values).to include('All ages is not included in the list')
    end
  end
end
