require 'spec_helper'

RSpec.describe AdminMailer, type: :mailer do
  describe 'send_weekly_digest_global' do
    it 'should send an email' do
      email = AdminMailer.with(user: 'foo@bar.test', machines_count: 1, locations_count: 1, machineless_locations: [ 'Sassy House' ], suggested_locations_count: 1, locations_added_count: 1, locations_deleted_count: 1, machine_comments_count: 1, machines_added_count: 1, machines_removed_count: 1, pictures_added_count: 1, pictures_removed_count: 1, contact_messages_count: 1, life_list_machines_added_count: 1234, locations_saved_count: 2345).send_weekly_digest_global

      assert_emails 1 do
        email.deliver_now
      end

      [ email.html_part, email.text_part ].each do |part|
        expect(part.body.to_s).to include('1,234 machines added to life lists')
        expect(part.body.to_s).to include('2,345 locations saved')
      end

      assert_equal [ 'admin@pinballmap.com' ], email.from
      assert_equal [ 'foo@bar.test' ], email.to
      assert_equal "Pinball Map - Weekly admin global digest - #{Date.today.strftime('%m/%d/%Y')}", email.subject
    end
  end
  describe 'send_daily_digest_region' do
    it 'should send a daily region digest email' do
      comment_item  = { location_name: 'Foo Bar', location_id: 1, machine_name: 'Attack from Mars', comment: 'plays great', user_name: 'alice' }
      removal_item  = { location_name: 'Foo Bar', location_id: 1, machine_name: 'Black Knight', user_name: 'bob' }
      picture_item  = { location_name: 'Foo Bar', location_id: 1, user_name: 'carol' }
      addition_item = { location_name: 'Foo Bar', location_id: 1, machine_name: 'Medieval Madness', user_name: 'dave' }
      metadata_item = { location_name: 'Foo Bar', location_id: 1, description: 'open late', user_name: 'erin' }
      new_user_item = { user_name: 'frank', joined_at: 2.days.ago, comments: [], additions: [ { location_name: 'Foo Bar', location_id: 1, machine_name: 'Centaur' } ], removals: [ { location_name: 'Foo Bar', location_id: 1, machine_name: 'Black Knight' } ], pictures: [] }
      email_subject = "Pinball Map - Daily activity digest (Portland) - #{(Date.today - 1.day).strftime('%m/%d/%Y')}"

      email = AdminMailer.with(email_to: 'foo@bar.test', email_subject: email_subject, region_name: 'Portland', machine_comments: [ comment_item ], machine_additions: [ addition_item ], machine_removals: [ removal_item ], pictures_added: [ picture_item ], location_metadata: [ metadata_item ], new_user_activity: [ new_user_item ], machine_comments_count: 1, machine_removals_count: 1, pictures_added_count: 1, location_metadata_count: 1, machines_added_count: 1, scores_added_count: 0).send_daily_digest_region

      assert_emails 1 do
        email.deliver_later
      end

      assert_equal [ 'foo@bar.test' ], email.to
      assert_equal [ 'admin@pinballmap.com' ], email.from
      assert_equal email_subject, email.subject

      [ email.html_part, email.text_part ].each do |part|
        expect(part.body.to_s).to include('Machine Additions', 'Medieval Madness', 'Location Metadata Updates', 'open late', 'New User Activity', 'frank', 'Additions:', 'Centaur')
      end
    end
  end

  describe 'send_daily_digest_global' do
    it 'should send a daily global digest email' do
      comment_item = { location_name: 'Foo Bar', location_id: 1, machine_name: 'Attack from Mars', comment: 'plays great', user_name: 'alice' }

      addition_item = { location_name: 'Foo Bar', location_id: 1, machine_name: 'Medieval Madness', user_name: 'dave' }
      new_user_item = { user_name: 'frank', joined_at: 2.days.ago, comments: [], additions: [ { location_name: 'Foo Bar', location_id: 1, machine_name: 'Centaur' } ], removals: [], pictures: [] }

      email = AdminMailer.with(user: 'foo@bar.test', machine_comments: [ comment_item ], machine_additions: [ addition_item ], machine_removals: [], pictures_added: [], location_metadata: [], remove_and_readd: [], new_user_activity: [ new_user_item ], machine_comments_count: 1, machine_removals_count: 0, pictures_added_count: 0, location_metadata_count: 0, machines_added_count: 1, scores_added_count: 0).send_daily_digest_global

      assert_emails 1 do
        email.deliver_later
      end

      assert_equal [ 'foo@bar.test' ], email.to
      assert_equal [ 'admin@pinballmap.com' ], email.from
      assert_equal "Pinball Map - Daily global activity digest - #{(Date.today - 1.day).strftime('%m/%d/%Y')}", email.subject

      [ email.html_part, email.text_part ].each do |part|
        expect(part.body.to_s).to include('Machine Additions', 'Medieval Madness', 'frank', 'Additions:', 'Centaur')
      end
    end
  end

  describe 'new location submitted' do
    it 'should send email on new location submission' do
      email = AdminMailer.with(to_users: [ 'foo@bar.test' ], region_id: nil, location_name: 'name', subject: 'Pinball Map - New location - name', location_machine: 'machine').send_new_location_notification

      assert_emails 1 do
        email.deliver_later
      end

      assert_equal email.to, [ 'foo@bar.test' ]
      assert_equal email.from, [ 'admin@pinballmap.com' ]
      assert_equal email.subject, 'Pinball Map - New location - name'
    end
  end
  describe 'send admin notification' do
    it 'should send email on new location submission' do
      email = AdminMailer.with(to_users: [ 'foo@bar.test' ], email: 'email', name: 'name', message: 'message', subject: 'Pinball Map - Message from name').send_admin_notification

      assert_emails 1 do
        email.deliver_later
      end

      assert_equal email.to, [ 'foo@bar.test' ]
      assert_equal email.reply_to, [ 'email' ]
      assert_equal email.from, [ 'admin@pinballmap.com' ]
      assert_equal email.subject, 'Pinball Map - Message from name'
    end
  end
end
