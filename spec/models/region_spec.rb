require 'spec_helper'

describe Region do
  before(:each) do
    @region = FactoryBot.create(:region, name: 'portland', full_name: 'Portland', id: 77, should_auto_delete_empty_locations: 1)
    @other_region = FactoryBot.create(:region, id: 78, name: 'chicago')
  end

  describe '#before_destroy' do
    it 'should update timestamp in status table' do
      @status = FactoryBot.create(:status, status_type: 'regions', updated_at: Time.current - 1.day)
      @region.destroy

      expect(@status.reload.updated_at).to be_within(1.second).of Time.current
    end
  end

  describe '#create' do
    it 'should update timestamp in status table' do
      @status = FactoryBot.create(:status, status_type: 'regions', updated_at: Time.current - 1.day)
      FactoryBot.create(:region, name: 'glendale', id: 23345)

      expect(@status.reload.updated_at).to be_within(1.second).of Time.current
    end
  end

  describe '#update' do
    it 'should update timestamp in status table' do
      @status = FactoryBot.create(:status, status_type: 'regions', updated_at: Time.current - 1.day)
      @other_region.update(full_name: 'Chicago')

      expect(@status.reload.updated_at).to be_within(1.second).of Time.current
    end
  end

  describe '#delete_empty_regionless_locations' do
    it 'should remove all empty global locations' do
      FactoryBot.create(:location, region: nil)
      not_empty = FactoryBot.create(:location, region: nil, name: 'not empty')
      FactoryBot.create(:location_machine_xref, location: not_empty, machine: FactoryBot.create(:machine))

      Region.delete_empty_regionless_locations

      expect(Location.all.count).to eq(1)
      expect(Location.first.name).to eq('not empty')
    end
  end

  describe '#delete_all_empty_locations' do
    it 'should remove all empty locations if the region has opted in to this functionality' do
      FactoryBot.create(:location, region: @region)
      not_empty = FactoryBot.create(:location, region: @region, name: 'not empty')
      FactoryBot.create(:location_machine_xref, location: not_empty, machine: FactoryBot.create(:machine))

      @region.delete_all_empty_locations

      expect(Location.all.count).to eq(1)
      expect(Location.first.name).to eq('not empty')
    end

    it 'should not remove all empty locations if the region has opted in to this functionality' do
      FactoryBot.create(:location, region: @other_region, name: 'empty')

      @other_region.delete_all_empty_locations

      expect(Location.all.count).to eq(1)
      expect(Location.first.name).to eq('empty')
    end
  end

  describe '#generate_daily_digest_email_body' do
    it 'returns empty collections and zero counts when there is no activity that day' do
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 2.day)
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::REMOVE_MACHINE_TYPE, created_at: Time.now - 2.day)

      result = @region.generate_daily_digest_email_body
      expect(result[:machine_comments]).to be_empty
      expect(result[:machine_additions]).to be_empty
      expect(result[:machine_removals]).to be_empty
      expect(result[:pictures_added]).to be_empty
      expect(result[:location_metadata]).to be_empty
      expect(result[:new_user_activity]).to be_empty
      expect(result[:machine_comments_count]).to eq(0)
      expect(result[:machine_removals_count]).to eq(0)
      expect(result[:pictures_added_count]).to eq(0)
      expect(result[:location_metadata_count]).to eq(0)
      expect(result[:machines_added_count]).to eq(0)
      expect(result[:scores_added_count]).to eq(0)
    end

    it 'returns activity types from yesterday, scoped to region, sorted appropriately, with correct counts' do
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day, location_name: 'Bar Place', machine_name: 'Black Knight', comment: 'tilty', user_name: 'alice')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day, location_name: 'Foo Place', machine_name: 'Attack from Mars', comment: 'plays great', user_name: 'bob')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::REMOVE_MACHINE_TYPE, created_at: Time.now - 1.day, location_name: 'Arcade One', machine_name: 'Centaur', user_name: 'carol')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::NEW_PICTURE_TYPE, created_at: Time.now - 1.day, location_name: 'Pinhead Pub', user_name: 'dave')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::NEW_LMX_TYPE, created_at: Time.now - 1.day, location_name: 'Zebra Bar', machine_name: 'Medieval Madness', user_name: 'erin')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::NEW_LMX_TYPE, created_at: Time.now - 1.day, location_name: 'Apple Bar', machine_name: 'Twilight Zone', user_name: 'erin')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::NEW_SCORE_TYPE, created_at: Time.now - 1.day)
      meta_location = FactoryBot.create(:location, region: @region, name: 'Meta Bar', description: 'now open late')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::LOCATION_METADATA_TYPE, created_at: Time.now - 1.day, location_name: 'Meta Bar', location: meta_location, user_name: 'frank')

      new_user = FactoryBot.create(:user, created_at: 3.days.ago)
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::REMOVE_MACHINE_TYPE, created_at: Time.now - 1.day, location_name: 'Newbie Arcade', machine_name: 'Firepower', user_name: new_user.username, user_id: new_user.id)
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::NEW_LMX_TYPE, created_at: Time.now - 1.day, location_name: 'Newbie Arcade', machine_name: 'Gorgar', user_name: new_user.username, user_id: new_user.id)
      FactoryBot.create(:user_submission, region_id: @other_region.id, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day, location_name: 'Elsewhere', machine_name: 'Centaur', comment: 'other region', user_name: new_user.username, user_id: new_user.id)

      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 2.day)
      FactoryBot.create(:user_submission, region_id: @other_region.id, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day)
      FactoryBot.create(:user_submission, region_id: @other_region.id, submission_type: UserSubmission::NEW_LMX_TYPE, created_at: Time.now - 1.day)

      result = @region.generate_daily_digest_email_body
      expect(result[:machine_comments]).to eq([
        { location_name: 'Bar Place', location_id: nil, machine_name: 'Black Knight', comment: 'tilty', user_name: 'alice' },
        { location_name: 'Foo Place', location_id: nil, machine_name: 'Attack from Mars', comment: 'plays great', user_name: 'bob' }
      ])
      expect(result[:machine_additions]).to eq([
        { location_name: 'Apple Bar', location_id: nil, machine_name: 'Twilight Zone', user_name: 'erin' },
        { location_name: 'Newbie Arcade', location_id: nil, machine_name: 'Gorgar', user_name: new_user.username },
        { location_name: 'Zebra Bar', location_id: nil, machine_name: 'Medieval Madness', user_name: 'erin' }
      ])
      expect(result[:location_metadata]).to eq([
        { location_name: 'Meta Bar', location_id: meta_location.id, description: 'now open late', user_name: 'frank' }
      ])
      expect(result[:location_metadata_count]).to eq(1)

      expect(result[:new_user_activity].length).to eq(1)
      new_user_entry = result[:new_user_activity].first
      expect(new_user_entry[:user_name]).to eq(new_user.username)
      expect(new_user_entry[:removals]).to eq([ { location_name: 'Newbie Arcade', location_id: nil, machine_name: 'Firepower' } ])
      expect(new_user_entry[:additions]).to eq([ { location_name: 'Newbie Arcade', location_id: nil, machine_name: 'Gorgar' } ])
      expect(new_user_entry[:comments]).to be_empty

      expect(result[:machine_removals]).to eq([
        { location_name: 'Arcade One', location_id: nil, machine_name: 'Centaur', user_name: 'carol' },
        { location_name: 'Newbie Arcade', location_id: nil, machine_name: 'Firepower', user_name: new_user.username }
      ])
      expect(result[:pictures_added]).to eq([
        { location_name: 'Pinhead Pub', location_id: nil, user_name: 'dave' }
      ])
      expect(result[:machine_comments_count]).to eq(2)
      expect(result[:machine_removals_count]).to eq(2)
      expect(result[:pictures_added_count]).to eq(1)
      expect(result[:machines_added_count]).to eq(3)
      expect(result[:scores_added_count]).to eq(1)
    end
  end

  describe '.generate_daily_digest_global_email_body' do
    it 'returns empty collections and zero counts when there is no activity that day' do
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 2.day)
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::REMOVE_MACHINE_TYPE, created_at: Time.now - 2.day)

      result = Region.generate_daily_digest_global_email_body
      expect(result[:machine_comments]).to be_empty
      expect(result[:machine_additions]).to be_empty
      expect(result[:machine_removals]).to be_empty
      expect(result[:pictures_added]).to be_empty
      expect(result[:location_metadata]).to be_empty
      expect(result[:new_user_activity]).to be_empty
      expect(result[:proxy_machine_additions]).to be_empty
      expect(result[:proxy_machine_comments]).to be_empty
      expect(result[:for_sale_comments]).to be_empty
      expect(result[:machine_comments_count]).to eq(0)
      expect(result[:machine_removals_count]).to eq(0)
      expect(result[:pictures_added_count]).to eq(0)
      expect(result[:location_metadata_count]).to eq(0)
      expect(result[:machines_added_count]).to eq(0)
      expect(result[:scores_added_count]).to eq(0)
    end

    it 'returns activity types from yesterday across all regions, sorted appropriately, with correct counts' do
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day, location_name: 'Alpha Bar', machine_name: 'Black Knight', comment: 'loud', user_name: 'alice')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day, location_name: 'Beta Bar', machine_name: 'Attack from Mars', comment: 'great', user_name: 'bob')
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::REMOVE_MACHINE_TYPE, created_at: Time.now - 1.day, location_name: 'Gamma Bar', machine_name: 'Twilight Zone', user_name: 'carol')
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::NEW_PICTURE_TYPE, created_at: Time.now - 1.day, location_name: 'Delta Lounge', user_name: 'dave')
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::NEW_LMX_TYPE, created_at: Time.now - 1.day, location_name: 'Epsilon Bar', machine_name: 'Medieval Madness', user_name: 'erin')
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::NEW_SCORE_TYPE, created_at: Time.now - 1.day)
      zeta_location = FactoryBot.create(:location, name: 'Zeta Bar', description: 'address is wrong')
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::LOCATION_METADATA_TYPE, created_at: Time.now - 1.day, location_name: 'Zeta Bar', location: zeta_location, user_name: 'frank')

      new_user = FactoryBot.create(:user, created_at: 3.days.ago)
      old_user = FactoryBot.create(:user, created_at: 10.days.ago)
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day, location_name: 'Eta Bar', machine_name: 'Centaur', comment: 'loud', user_name: new_user.username, user_id: new_user.id)
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::REMOVE_MACHINE_TYPE, created_at: Time.now - 1.day, location_name: 'Eta Bar', machine_name: 'Centaur', user_name: new_user.username, user_id: new_user.id)
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::NEW_LMX_TYPE, created_at: Time.now - 1.day, location_name: 'Iota Bar', machine_name: 'Gorgar', user_name: new_user.username, user_id: new_user.id)
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day, location_name: 'Theta Bar', machine_name: 'Black Knight', comment: 'old user', user_name: old_user.username, user_id: old_user.id)

      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 2.day)

      result = Region.generate_daily_digest_global_email_body
      expect(result[:machine_comments]).to include(
        { location_name: 'Alpha Bar', location_id: nil, machine_name: 'Black Knight', comment: 'loud', user_name: 'alice' },
        { location_name: 'Beta Bar', location_id: nil, machine_name: 'Attack from Mars', comment: 'great', user_name: 'bob' }
      )
      expect(result[:machine_removals]).to include(
        { location_name: 'Gamma Bar', location_id: nil, machine_name: 'Twilight Zone', user_name: 'carol' }
      )
      expect(result[:pictures_added]).to eq([
        { location_name: 'Delta Lounge', location_id: nil, user_name: 'dave' }
      ])
      expect(result[:location_metadata]).to eq([
        { location_name: 'Zeta Bar', location_id: zeta_location.id, description: 'address is wrong', user_name: 'frank' }
      ])

      expect(result[:new_user_activity].length).to eq(1)
      new_user_entry = result[:new_user_activity].first
      expect(new_user_entry[:user_name]).to eq(new_user.username)
      expect(new_user_entry[:joined_at]).to be_within(1.second).of(new_user.created_at)
      expect(new_user_entry[:comments]).to eq([ { location_name: 'Eta Bar', location_id: nil, machine_name: 'Centaur', comment: 'loud' } ])
      expect(new_user_entry[:removals]).to eq([ { location_name: 'Eta Bar', location_id: nil, machine_name: 'Centaur' } ])
      expect(new_user_entry[:additions]).to eq([ { location_name: 'Iota Bar', location_id: nil, machine_name: 'Gorgar' } ])
      expect(new_user_entry[:pictures]).to be_empty

      expect(result[:machine_additions]).to eq([
        { location_name: 'Epsilon Bar', location_id: nil, machine_name: 'Medieval Madness', user_name: 'erin' },
        { location_name: 'Iota Bar', location_id: nil, machine_name: 'Gorgar', user_name: new_user.username }
      ])
      expect(result[:machines_added_count]).to eq(2)
      expect(result[:scores_added_count]).to eq(1)
    end

    it 'returns empty proxy machine collections when there is no proxy machine activity' do
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_LMX_TYPE, machine_id: 999, created_at: Time.now - 1.day)
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_CONDITION_TYPE, machine_id: 999, created_at: Time.now - 1.day)

      result = Region.generate_daily_digest_global_email_body
      expect(result[:proxy_machine_additions]).to be_empty
      expect(result[:proxy_machine_comments]).to be_empty
    end

    it 'captures new_lmx submissions for all three proxy machine IDs' do
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_LMX_TYPE, machine_id: 847, created_at: Time.now - 1.day, location_name: 'Arcade One', machine_name: 'Proxy Machine A', user_name: 'alice')
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_LMX_TYPE, machine_id: 3251, created_at: Time.now - 1.day, location_name: 'Bar Two', machine_name: 'Proxy Machine B', user_name: 'bob')
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_LMX_TYPE, machine_id: 1116, created_at: Time.now - 1.day, location_name: 'Club Three', machine_name: 'Proxy Machine C', user_name: 'carol')
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_LMX_TYPE, machine_id: 999, created_at: Time.now - 1.day, location_name: 'Not A Proxy', machine_name: 'Real Machine', user_name: 'dave')

      result = Region.generate_daily_digest_global_email_body
      expect(result[:proxy_machine_additions]).to eq([
        { location_name: 'Arcade One', location_id: nil, machine_name: 'Proxy Machine A', user_name: 'alice' },
        { location_name: 'Bar Two', location_id: nil, machine_name: 'Proxy Machine B', user_name: 'bob' },
        { location_name: 'Club Three', location_id: nil, machine_name: 'Proxy Machine C', user_name: 'carol' }
      ])
    end

    it 'captures new_condition submissions for all three proxy machine IDs' do
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_CONDITION_TYPE, machine_id: 847, created_at: Time.now - 1.day, location_name: 'Arcade One', machine_name: 'Proxy Machine A', comment: 'not a real pinball machine', user_name: 'alice')
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_CONDITION_TYPE, machine_id: 3251, created_at: Time.now - 1.day, location_name: 'Bar Two', machine_name: 'Proxy Machine B', comment: 'this is a jukebox', user_name: 'bob')
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_CONDITION_TYPE, machine_id: 1116, created_at: Time.now - 1.day, location_name: 'Club Three', machine_name: 'Proxy Machine C', comment: 'proxy for darts', user_name: 'carol')
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_CONDITION_TYPE, machine_id: 999, created_at: Time.now - 1.day, location_name: 'Not A Proxy', machine_name: 'Real Machine', comment: 'plays great', user_name: 'dave')

      result = Region.generate_daily_digest_global_email_body
      expect(result[:proxy_machine_comments]).to eq([
        { location_name: 'Arcade One', location_id: nil, machine_name: 'Proxy Machine A', comment: 'not a real pinball machine', user_name: 'alice' },
        { location_name: 'Bar Two', location_id: nil, machine_name: 'Proxy Machine B', comment: 'this is a jukebox', user_name: 'bob' },
        { location_name: 'Club Three', location_id: nil, machine_name: 'Proxy Machine C', comment: 'proxy for darts', user_name: 'carol' }
      ])
    end

    it 'excludes proxy machine submissions from outside the digest window' do
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_LMX_TYPE, machine_id: 847, created_at: Time.now - 2.days, location_name: 'Old Arcade', machine_name: 'Proxy Machine A', user_name: 'alice')
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_CONDITION_TYPE, machine_id: 847, created_at: Time.now - 2.days, location_name: 'Old Arcade', machine_name: 'Proxy Machine A', comment: 'too old', user_name: 'alice')

      result = Region.generate_daily_digest_global_email_body
      expect(result[:proxy_machine_additions]).to be_empty
      expect(result[:proxy_machine_comments]).to be_empty
    end

    it 'returns empty for_sale_comments when there is no matching activity' do
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day, comment: 'plays great')

      result = Region.generate_daily_digest_global_email_body
      expect(result[:for_sale_comments]).to be_empty
    end

    it 'captures new_condition submissions whose comment mentions "for sale", case-insensitively' do
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day, location_name: 'Arcade One', machine_name: 'Medieval Madness', comment: 'this machine is for sale, contact me', user_name: 'alice')
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day, location_name: 'Bar Two', machine_name: 'Twilight Zone', comment: 'FOR SALE $6000 obo', user_name: 'bob')
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 1.day, location_name: 'Club Three', machine_name: 'Centaur', comment: 'plays great, no issues', user_name: 'carol')

      result = Region.generate_daily_digest_global_email_body
      expect(result[:for_sale_comments]).to eq([
        { location_name: 'Arcade One', location_id: nil, machine_name: 'Medieval Madness', comment: 'this machine is for sale, contact me', user_name: 'alice' },
        { location_name: 'Bar Two', location_id: nil, machine_name: 'Twilight Zone', comment: 'FOR SALE $6000 obo', user_name: 'bob' }
      ])
    end

    it 'excludes for_sale comments from outside the digest window' do
      FactoryBot.create(:user_submission, submission_type: UserSubmission::NEW_CONDITION_TYPE, created_at: Time.now - 2.days, location_name: 'Old Arcade', machine_name: 'Medieval Madness', comment: 'for sale', user_name: 'alice')

      result = Region.generate_daily_digest_global_email_body
      expect(result[:for_sale_comments]).to be_empty
    end

    it 'deduplicates location_metadata to only the most recent submission per location' do
      zeta_location = FactoryBot.create(:location, name: 'Zeta Bar', description: 'final description')
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::LOCATION_METADATA_TYPE, created_at: Time.now - 1.day - 2.hours, location_name: 'Zeta Bar', location: zeta_location, user_name: 'first_editor')
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::LOCATION_METADATA_TYPE, created_at: Time.now - 1.day - 1.hour, location_name: 'Zeta Bar', location: zeta_location, user_name: 'second_editor')
      FactoryBot.create(:user_submission, region_id: nil, submission_type: UserSubmission::LOCATION_METADATA_TYPE, created_at: Time.now - 1.day, location_name: 'Zeta Bar', location: zeta_location, user_name: 'final_editor')

      result = Region.generate_daily_digest_global_email_body
      expect(result[:location_metadata].length).to eq(1)
      expect(result[:location_metadata].first[:user_name]).to eq('final_editor')
      expect(result[:location_metadata_count]).to eq(1)
    end
  end

  describe '#generate_weekly_global_email_body' do
    it 'should generate a string containing metrics about global locations' do
      FactoryBot.create(:location, region: @region, name: 'Another Region Location')

      FactoryBot.create(:location, region: nil, name: 'Empty Location', city: 'Troy', state: 'OR')
      FactoryBot.create(:location, region: nil, name: 'Another Empty Location', city: 'Rochester', state: 'OR', created_at: Date.today - 2.week)

      FactoryBot.create(:user, username: 'new_user_01', email: 'new_user_01@email.test')
      FactoryBot.create(:user, username: 'new_user_02', email: 'new_user_02@email.test')

      FactoryBot.create(:user_submission, region: nil, submission_type: 'suggest_location')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: 'suggest_location')

      FactoryBot.create(:user_submission, region: nil, submission_type: 'new_condition')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: 'new_condition')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: 'new_condition', deleted_at: Date.today)

      location_added_today = FactoryBot.create(:location, region: nil, name: 'Location Added Today')
      FactoryBot.create(:location_machine_xref, location: location_added_today, machine: FactoryBot.create(:machine))

      FactoryBot.create(:user_submission, region: nil, submission_type: 'new_lmx')
      FactoryBot.create(:user_submission, region: nil, submission_type: 'new_lmx')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: 'new_lmx')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'new_lmx',  created_at: Date.today - 2.week)

      FactoryBot.create(:user_submission, region: nil, submission_type: 'remove_machine')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: 'remove_machine')

      FactoryBot.create(:user_submission, region: nil, submission_type: 'new_msx')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: 'new_msx')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: 'new_msx', deleted_at: Date.today)

      FactoryBot.create(:user_submission, region: nil, submission_type: 'delete_location')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: 'delete_location')
      FactoryBot.create(:user_submission, region: nil, submission_type: 'delete_location')

      FactoryBot.create(:user_submission, region: nil, submission: 'foo', submission_type: UserSubmission::NEW_PICTURE_TYPE, created_at: Time.now - 1.day)
      FactoryBot.create(:user_submission, region_id: @region.id, submission: 'bar', submission_type: UserSubmission::NEW_PICTURE_TYPE, created_at: Time.now - 1.day)

      FactoryBot.create(:user_submission, region: nil, submission_type: UserSubmission::LOCATION_METADATA_TYPE)
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::LOCATION_METADATA_TYPE)

      FactoryBot.create(:user_submission, region: nil, submission_type: UserSubmission::CONFIRM_LOCATION_TYPE)
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::CONFIRM_LOCATION_TYPE)

      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: UserSubmission::IC_TOGGLE_TYPE)

      life_list_user = User.find_by(username: 'new_user_01')
      FactoryBot.create(:user_machine_xref, user: life_list_user)
      FactoryBot.create(:user_machine_xref, user: life_list_user)
      FactoryBot.create(:user_machine_xref, user: life_list_user, created_at: Date.today - 2.week)

      FactoryBot.create(:user_fave_location, user: life_list_user, location: location_added_today)
      FactoryBot.create(:user_fave_location, user: User.find_by(username: 'new_user_02'), location: location_added_today)
      FactoryBot.create(:user_fave_location, user: life_list_user, location: Location.find_by(name: 'Empty Location'), created_at: Date.today - 2.week)

      expect(Region.generate_weekly_global_email_body[:life_list_machines_added_count]).to eq(2)
      expect(Region.generate_weekly_global_email_body[:locations_saved_count]).to eq(2)
      expect(Region.generate_weekly_global_email_body[:machineless_locations]).to eq([ 'Another Region Location (Portland, OR)', 'Empty Location (Troy, OR)', 'Another Empty Location (Rochester, OR)' ])
      expect(Region.generate_weekly_global_email_body[:suggested_locations_count]).to eq(2)
      expect(Region.generate_weekly_global_email_body[:locations_added_count]).to eq(3)
      expect(Region.generate_weekly_global_email_body[:locations_deleted_count]).to eq(3)
      expect(Region.generate_weekly_global_email_body[:machine_comments_count]).to eq(2)
      expect(Region.generate_weekly_global_email_body[:machines_added_count]).to eq(4)
      expect(Region.generate_weekly_global_email_body[:machines_removed_count]).to eq(2)
      expect(Region.generate_weekly_global_email_body[:pictures_added_count]).to eq(2)
      expect(Region.generate_weekly_global_email_body[:scores_added_count]).to eq(2)
      expect(Region.generate_weekly_global_email_body[:scores_deleted_count]).to eq(1)
      expect(Region.generate_weekly_global_email_body[:machine_comments_deleted_count]).to eq(1)
      expect(Region.generate_weekly_global_email_body[:location_metadata_count]).to eq(2)
      expect(Region.generate_weekly_global_email_body[:locations_confirmed_count]).to eq(2)
      expect(Region.generate_weekly_global_email_body[:ic_toggles_count]).to eq(1)
      expect(Region.generate_weekly_global_email_body[:user_submissions_count]).to eq(22)
      expect(Region.generate_weekly_global_email_body[:new_users_count]).to eq(2)
    end
  end

  describe '#generate_weekly_admin_email_body' do
    it 'should generate a string containing metrics about the region condition' do
      FactoryBot.create(:location, region: @another_region)

      FactoryBot.create(:location, region: @region, name: 'Empty Location', city: 'Troy', state: 'OR')
      FactoryBot.create(:location, region: @region, name: 'Another Empty Location', city: 'Rochester', state: 'OR', created_at: Date.today - 2.week)

      FactoryBot.create(:user_submission, region: @region, submission_type: 'suggest_location')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'suggest_location')
      FactoryBot.create(:user_submission, region: @another_region, submission_type: 'suggest_location')

      FactoryBot.create(:user_submission, region: @region, submission_type: 'new_condition')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'new_condition')
      FactoryBot.create(:user_submission, region: @another_region, submission_type: 'new_condition')

      location_added_today = FactoryBot.create(:location, region: @region)
      FactoryBot.create(:user_submission, region: @region, location: location_added_today, submission_type: 'new_lmx')

      FactoryBot.create(:user_submission, region: @region, submission_type: 'remove_machine')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'remove_machine')
      FactoryBot.create(:user_submission, region: @another_region, submission_type: 'remove_machine')

      FactoryBot.create(:user_submission, region: @region, submission_type: 'delete_location')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'delete_location')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'delete_location')
      FactoryBot.create(:user_submission, region: @another_region, submission_type: 'delete_location')

      FactoryBot.create(:user_submission, region: nil, submission_type: 'new_msx')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: 'new_msx')
      FactoryBot.create(:user_submission, region_id: @region.id, submission_type: 'new_msx')

      FactoryBot.create(:user_submission, region: @region, submission_type: 'new_lmx')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'new_lmx')
      FactoryBot.create(:user_submission, region: @another_region, submission_type: 'new_lmx')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'new_lmx',  created_at: Date.today - 2.week)

      FactoryBot.create(:event, region: @region, created_at: Date.today - 2.week)
      FactoryBot.create(:event, region: @region, end_date: Date.today - 2.week)
      FactoryBot.create(:event, region: @region)
      FactoryBot.create(:event, region: @region)
      FactoryBot.create(:event, region: @region)

      FactoryBot.create(:user_submission, region: @region, submission_type: 'contact_us')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'contact_us')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'contact_us')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'contact_us')
      FactoryBot.create(:user_submission, region: @region, submission_type: 'contact_us')
      FactoryBot.create(:user_submission, region: @another_region, submission_type: 'contact_us')

      FactoryBot.create(:suggested_location, region: @region, name: 'SL 1', machines: 'Batman', street: '123 Eye Way')
      FactoryBot.create(:suggested_location, region: @region, name: 'SL 2', machines: 'Batman', street: '123 Eye Way')

      FactoryBot.create(:user_submission, region: @region, submission: 'foo', submission_type: UserSubmission::NEW_PICTURE_TYPE, created_at: Time.now - 1.day)
      FactoryBot.create(:user_submission, region: @region, submission: 'bar', submission_type: UserSubmission::NEW_PICTURE_TYPE, created_at: Time.now - 1.day)

      FactoryBot.create(:user_submission, region: @region, submission_type: UserSubmission::LOCATION_METADATA_TYPE)
      FactoryBot.create(:user_submission, region: @another_region, submission_type: UserSubmission::LOCATION_METADATA_TYPE)

      FactoryBot.create(:user_submission, region: @region, submission_type: UserSubmission::CONFIRM_LOCATION_TYPE)
      FactoryBot.create(:user_submission, region: @another_region, submission_type: UserSubmission::CONFIRM_LOCATION_TYPE)

      FactoryBot.create(:user_submission, region: @region, submission_type: UserSubmission::IC_TOGGLE_TYPE)
      FactoryBot.create(:user_submission, region: @region, submission_type: UserSubmission::IC_TOGGLE_TYPE)

      expect(@region.generate_weekly_admin_email_body[:suggested_locations]).to eq([ 'SL 1', 'SL 2' ])
      expect(@region.generate_weekly_admin_email_body[:machineless_locations]).to eq([ 'Empty Location (Troy, OR)', 'Another Empty Location (Rochester, OR)', 'Test Location Name (Portland, OR)' ])
      expect(@region.generate_weekly_admin_email_body[:suggested_locations_count]).to eq(2)
      expect(@region.generate_weekly_admin_email_body[:locations_added_count]).to eq(2)
      expect(@region.generate_weekly_admin_email_body[:locations_deleted_count]).to eq(3)
      expect(@region.generate_weekly_admin_email_body[:machine_comments_count]).to eq(2)
      expect(@region.generate_weekly_admin_email_body[:machines_added_count]).to eq(3)
      expect(@region.generate_weekly_admin_email_body[:machines_removed_count]).to eq(2)
      expect(@region.generate_weekly_admin_email_body[:contact_messages_count]).to eq(5)
      expect(@region.generate_weekly_admin_email_body[:events_count]).to eq(5)
      expect(@region.generate_weekly_admin_email_body[:pictures_added_count]).to eq(2)
      expect(@region.generate_weekly_admin_email_body[:scores_added_count]).to eq(2)
      expect(@region.generate_weekly_admin_email_body[:full_name]).to eq('Portland')
      expect(@region.generate_weekly_admin_email_body[:location_metadata_count]).to eq(1)
      expect(@region.generate_weekly_admin_email_body[:locations_confirmed_count]).to eq(1)
      expect(@region.generate_weekly_admin_email_body[:ic_toggles_count]).to eq(2)
      expect(@region.generate_weekly_admin_email_body[:user_submissions_count]).to eq(25)
    end
  end

  describe '#n_recent_scores' do
    it 'should return the most recent n scores' do
      lmx = FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location, region: @region))
      one = FactoryBot.create(:machine_score_xref, location_machine_xref: lmx, created_at: '2001-01-01')
      two = FactoryBot.create(:machine_score_xref, location_machine_xref: lmx, created_at: '2001-02-01')
      FactoryBot.create(:machine_score_xref, location_machine_xref: lmx, created_at: '2001-03-01')

      expect(@region.n_recent_scores(2)).to eq([ one, two ])
    end
  end

  describe '#n_high_rollers' do
    it 'should return the high n rollers' do
      scores = []
      lmx = FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location, region: @region))

      3.times { |n| scores << FactoryBot.create(:machine_score_xref, location_machine_xref: lmx, user: FactoryBot.create(:user, username: "ssw#{n}")) }
      scores << FactoryBot.create(:machine_score_xref, location_machine_xref: lmx, user: User.find_by_username('ssw0'))

      expect(@region.n_high_rollers(1)).to include(
        'ssw0' => [ scores[3], scores[0] ]
      )
    end
  end

  describe '#emailContact' do
    it 'should return a default email address if no users are in region' do
      expect(@region.primary_email_contact).to eq('email_not_found@noemailfound.noemail')
    end
    it 'should return the primary email contact if they are flagged' do
      FactoryBot.create(:user, region: @region, email: 'not@primary.test')
      FactoryBot.create(:user, region: @region, email: 'is@primary.test', is_primary_email_contact: 1)

      expect(@region.primary_email_contact).to eq('is@primary.test')
    end
    it 'should return the first user if there is no primary email contact' do
      FactoryBot.create(:user, region: @region, email: 'first@first.test')
      FactoryBot.create(:user, region: @region, email: 'second@second.test')

      expect(@region.primary_email_contact).to eq('first@first.test')
    end
  end

  describe '#locations_count' do
    it 'should return an int representing the number of locations in the region' do
      FactoryBot.create(:location, region: @region)
      FactoryBot.create(:location, region: @region)

      expect(@region.locations_count).to eq(2)
    end
  end

  describe '#machines_count' do
    it 'should return an int representing the number of machines in the region' do
      FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location, region: @region))
      FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location, region: @region))
      FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location, region: @region))
      FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location, region: @region))

      FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location, region: @other_region))

      expect(@region.machines_count).to eq(4)
    end
  end

  describe '#all_admin_email_addresses' do
    it 'should return a default email address if no users are in region' do
      expect(@region.all_admin_email_addresses).to eq([ 'email_not_found@noemailfound.noemail' ])
    end
    it 'should return all admin email addresses' do
      FactoryBot.create(:user, region: @region, email: 'not@primary.test')
      FactoryBot.create(:user, region: @region, email: 'is@primary.test', is_primary_email_contact: 1)

      expect(@region.all_admin_email_addresses).to eq([ 'is@primary.test', 'not@primary.test' ])
    end
  end

  describe '#available_search_sections' do
    it 'should not return zone as a search section if the region has no zones' do
      expect(@region.available_search_sections).to eq("['location', 'city', 'machine', 'type']")

      FactoryBot.create(:location, region: @region, name: 'Cleo', zone: FactoryBot.create(:zone, region: @region, name: 'Alberta'))

      expect(@region.reload.available_search_sections).to eq("['location', 'city', 'machine', 'type', 'zone']")
    end

    it 'should not return operator as a search section if the region has no operators OR there are no regionless operators' do
      expect(@region.available_search_sections).to eq("['location', 'city', 'machine', 'type']")

      FactoryBot.create(:operator, region: @region)

      expect(@region.reload.available_search_sections).to eq("['location', 'city', 'machine', 'type', 'operator']")

      Operator.delete_all
      FactoryBot.create(:operator, region: nil)

      expect(@region.reload.available_search_sections).to eq("['location', 'city', 'machine', 'type', 'operator']")
    end

    it 'should display all search sections when an operator and zone are present' do
      FactoryBot.create(:location, region: @region, name: 'Cleo', zone: FactoryBot.create(:zone, region: @region, name: 'Alberta'))
      FactoryBot.create(:location, region: @region, name: 'Cleo', operator: FactoryBot.create(:operator, name: 'Quarter Bean', region: @region))

      expect(@region.reload.available_search_sections).to eq("['location', 'city', 'machine', 'type', 'operator', 'zone']")
    end
  end

  describe '#move_to_new_region' do
    it 'moves over all locations' do
      FactoryBot.create(:location, region: @region, name: 'Sass')
      FactoryBot.create(:location, region: @region, name: 'Cleo')

      @region.move_to_new_region(@other_region)

      expect(@region.locations.count).to eq(0)
      expect(@other_region.locations.count).to eq(2)
    end

    it 'moves over all events' do
      FactoryBot.create(:event, region: @region, name: 'Sass')
      FactoryBot.create(:event, region: @region, name: 'Cleo')

      @region.move_to_new_region(@other_region)

      expect(@region.events.count).to eq(0)
      expect(@other_region.events.count).to eq(2)
    end

    it 'moves over all operators' do
      FactoryBot.create(:operator, region: @region, name: 'Sass')
      FactoryBot.create(:operator, region: @region, name: 'Cleo')

      @region.move_to_new_region(@other_region)

      expect(@region.operators.count).to eq(0)
      expect(@other_region.operators.count).to eq(2)
    end

    it 'moves over all region_link_xrefs' do
      FactoryBot.create(:region_link_xref, region: @region, name: 'Sass')
      FactoryBot.create(:region_link_xref, region: @region, name: 'Cleo')

      @region.move_to_new_region(@other_region)

      expect(@region.region_link_xrefs.count).to eq(0)
      expect(@other_region.region_link_xrefs.count).to eq(2)
    end

    it 'moves over all admins' do
      FactoryBot.create(:user, region: @region, username: 'Sass')
      FactoryBot.create(:user, region: @region, username: 'Cleo')

      @region.move_to_new_region(@other_region)

      expect(@region.users.count).to eq(0)
      expect(@other_region.users.count).to eq(2)
    end

    it 'moves over all zones' do
      FactoryBot.create(:zone, region: @region, name: 'Sass')
      FactoryBot.create(:zone, region: @region, name: 'Cleo')

      @region.move_to_new_region(@other_region)

      expect(@region.zones.count).to eq(0)
      expect(@other_region.zones.count).to eq(2)
    end

    it 'moves over all user submissions' do
      FactoryBot.create(:user_submission, region: @region)
      FactoryBot.create(:user_submission, region: @region)

      @region.move_to_new_region(@other_region)

      expect(@region.user_submissions.count).to eq(0)
      expect(@other_region.user_submissions.count).to eq(2)
    end
  end

  describe '#motd' do
    it 'should return a default message if field is null or ryan-defined values' do
      expect(@region.motd).to eq('To help keep Pinball Map running, consider a donation! https://pinballmap.com/donate')

      @region.motd = 'foo'
      @region.save

      expect(@region.reload.motd).to eq('foo')
    end
  end
end
