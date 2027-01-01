require 'spec_helper'

describe UsersController do
  describe 'Profile', type: :feature, js: true do
    before(:each) do
      @user = FactoryBot.create(:user, username: 'ssw', email: 'ssw@yeah.test', created_at: '02/02/2016')
      login(@user)
    end

    it 'sets page title appropriately' do
      visit "/users/#{@user.id}/profile"

      title = @user.username + "'s User Profile - Pinball Map"

      desc_tag = "meta[property=\"og:title\"][content=\"#{title}\"]"
      expect(page.body).to have_css(desc_tag, visible: :hidden)
      expect(page.title).to eq(title)
    end

    it 'looks up by user_id or username' do
      title = @user.username + "'s User Profile - Pinball Map"

      visit "/users/#{@user.id}/profile"

      expect(page.title).to eq(title)

      visit "/users/#{@user.username}/profile"

      expect(page.title).to eq(title)
    end

    it 'works when username has a period' do
      @user_period = FactoryBot.create(:user, username: 'ssw.pbm', email: 'ssw.pbm@yeah.test', created_at: '02/02/2016')
      title = @user_period.username + "'s User Profile - Pinball Map"

      visit "/users/#{@user_period.username}/profile"

      expect(page.title).to eq(title)
    end

    it 'lists saved locations' do
      FactoryBot.create(:user_fave_location, user: @user, location: FactoryBot.create(:location, name: 'Foo'))
      FactoryBot.create(:user_fave_location, user: @user, location: FactoryBot.create(:location, name: 'Bar'))
      FactoryBot.create(:user_fave_location, location: FactoryBot.create(:location, name: 'Baz'))

      visit "/users/#{@user.id}/profile"

      expect(page).to have_content('Saved Locations:')
      expect(page).to have_link('Foo')
      expect(page).to have_link('Bar')

      expect(page).to_not have_link('Baz')
    end

    it 'display metrics about the users account' do
      FactoryBot.create(:user_submission, user: @user, location: FactoryBot.create(:location, id: 100), submission_type: UserSubmission::NEW_LMX_TYPE)
      @user.update_column(:num_machines_added, 1)
      FactoryBot.create(:user_submission, user: @user, location: Location.find(100), submission_type: UserSubmission::NEW_CONDITION_TYPE)
      @user.update_column(:num_lmx_comments_left, 1)
      FactoryBot.create(:user_submission, user: @user, location: FactoryBot.create(:location, id: 200), submission_type: UserSubmission::REMOVE_MACHINE_TYPE)
      @user.update_column(:num_machines_removed, 1)
      FactoryBot.create(:user_submission, user: @user, location: FactoryBot.create(:location, id: 300), submission_type: UserSubmission::REMOVE_MACHINE_TYPE)
      @user.update_column(:num_machines_removed, 2)
      FactoryBot.create(:user_submission, user: @user, submission_type: UserSubmission::SUGGEST_LOCATION_TYPE)
      @user.update_column(:num_locations_suggested, 1)
      FactoryBot.create(:user_submission, user: @user, submission_type: UserSubmission::SUGGEST_LOCATION_TYPE)
      @user.update_column(:num_locations_suggested, 2)
      FactoryBot.create(:user_submission, user: @user, submission_type: UserSubmission::SUGGEST_LOCATION_TYPE)
      @user.update_column(:num_locations_suggested, 3)
      FactoryBot.create(:user_submission, user: @user, location: FactoryBot.create(:location, id: 400), submission_type: UserSubmission::LOCATION_METADATA_TYPE)
      FactoryBot.create(:user_submission, user: @user, location: FactoryBot.create(:location, id: 500, name: 'Location One'), machine: FactoryBot.create(:machine, name: 'Machine One'), submission_type: UserSubmission::NEW_SCORE_TYPE, submission: 'ssw added a high score of 1 on Machine One at Location One', created_at: '2016-01-02')
      @user.update_column(:num_msx_scores_added, 1)

      machine = FactoryBot.create(:machine, name: 'Machine Two')
      lmx = FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location), machine: machine)
      FactoryBot.create(:user_submission, user: @user, location: Location.find(400), submission_type: UserSubmission::LOCATION_METADATA_TYPE)

      FactoryBot.create(:user_submission, user: @user, location: Location.find(500), machine: machine, submission_type: UserSubmission::NEW_SCORE_TYPE, submission: 'ssw added a high score of 2 on Machine Two at Location One', created_at: '2016-01-01')
      @user.update_column(:num_msx_scores_added, 2)
      FactoryBot.create(:user_submission, user: @user, location: Location.find(400), machine: machine, submission_type: UserSubmission::NEW_SCORE_TYPE, submission: 'ssw added a high score of 3 on Machine Two at Location Two', created_at: '2016-01-01')
      @user.update_column(:num_msx_scores_added, 3)

      FactoryBot.create(:machine_score_xref, user: @user, location_machine_xref: lmx, machine: machine, score: 3)
      FactoryBot.create(:user_machine_xref, user: @user, machine: machine)

      login
      visit "/users/#{@user.id}/profile"

      expect(page).to have_link('ssw')
      expect(page).to_not have_content('Operator:')
      expect(page).to have_content('Member since: Feb 02, 2016')
      expect(page).to have_content("1\nMACHINES ADDED")
      expect(page).to have_content("2\nMACHINES REMOVED")
      expect(page).to have_content("1\nMACHINE COMMENTS")
      expect(page).to have_content("3\nLOCATIONS SUBMITTED")
      expect(page).to have_content("5\nLOCATIONS EDITED")
      expect(page).to have_content("Machine Two\nHighest score: 3")

      expect(page).to_not have_content('Saved Locations:')
    end

    it 'shows when user is an operator' do
      operator = FactoryBot.create(:operator, region: nil, id: 465, name: 'Gold Star Pinball')
      user = FactoryBot.create(:user, username: 'sswb', email: 'sswb@yeah.test', created_at: '02/02/2016', operator: operator)
      login(user)

      visit "/users/#{user.id}/profile"

      expect(page).to have_content('Operator: Gold Star Pinball')
    end

    it 'returns zeros when appropriate' do
      visit "/users/#{@user.id}/profile"

      expect(page).to have_content("0\nTOTAL CONTRIBUTIONS")
      expect(page).to have_content("0\nMACHINES ADDED")
      expect(page).to have_content("0\nMACHINES REMOVED")
      expect(page).to have_content("0\nMACHINE COMMENTS")
      expect(page).to have_content("0\nLOCATIONS SUBMITTED")
    end

    it 'adds commas to high scores' do
      machine = FactoryBot.create(:machine, name: 'Machine One')
      lmx = FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location), machine: machine)
      FactoryBot.create(:machine_score_xref, user: @user, location_machine_xref: lmx, machine: machine, score: 2000000)
      FactoryBot.create(:user_machine_xref, user: @user, machine: machine)

      login
      visit "/users/#{@user.id}/profile"

      expect(page).to have_content("Machine One\nHighest score: 2,000,000")
    end

    it 'shows all scores, average, and count when more than one on a machine' do
      machine = FactoryBot.create(:machine, name: 'Machine One')

      lmx = FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location), machine: machine)

      FactoryBot.create(:machine_score_xref, user: @user, location_machine_xref: lmx, machine: machine, score: 2000000)
      FactoryBot.create(:user_machine_xref, user: @user, machine: machine)

      login
      visit "/users/#{@user.id}/profile"

      expect(page).to have_content("Machine One\nHighest score: 2,000,000")
      expect(page).to_not have_content("All scores:")
      expect(page).to_not have_content("Count:")
      expect(page).to_not have_content("Average:")

      FactoryBot.create(:machine_score_xref, user: @user, location_machine_xref: lmx, machine: machine, score: 1000000)

      visit "/users/#{@user.id}/profile"

      expect(page).to have_content("Machine One\nHighest score: 2,000,000")
      expect(page).to have_content("All scores:\n2,000,000\n1,000,000")
      expect(page).to have_content("Count: 2")
      expect(page).to have_content("Average: 1,500,000")
    end

    describe 'editing and deleting scores' do
      before(:each) do
        @machine = FactoryBot.create(:machine, name: 'Machine One')
        FactoryBot.create(:user_machine_xref, user: @user, machine: @machine)
        removed_lmx = FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location), machine: @machine)
        @removed_machine_score = FactoryBot.create(:machine_score_xref, user: @user, location_machine_xref: removed_lmx, machine: @machine, score: 2000000)
        @locationless_score = FactoryBot.create(:machine_score_xref, user: @user, location_machine_xref: nil, machine: @machine, score: 1000000)
        removed_lmx.update_column(:deleted_at, Time.current)
      end

      it 'edits a score and refreshes the machine entry' do
        visit "/users/#{@user.id}/profile"

        find(".life_list_score[data-url='/machine_score_xrefs/#{@locationless_score.id}'] .edit_life_list_score").click
        find('.life_list_score_form input').set('4000000')
        find('.life_list_score_form .save_button').click

        expect(page).to have_content('Highest score: 4,000,000')
        expect(page).to have_content('Average: 3,000,000')
        expect(@locationless_score.reload.score).to eq(4000000)
      end

      it 'restores the score when an edit is cancelled' do
        visit "/users/#{@user.id}/profile"

        first('.edit_life_list_score').click
        click_button 'Cancel'

        expect(page).to have_no_css('.life_list_score_form')
        expect(page).to have_css('.edit_life_list_score', count: 2)
      end

      it 'deletes scores, then lets you remove the machine' do
        visit "/users/#{@user.id}/profile"

        accept_confirm { find(".life_list_score[data-url='/machine_score_xrefs/#{@removed_machine_score.id}'] .delete_life_list_score").click }

        expect(page).to have_content("Highest score:\n1,000,000")
        expect(page).to have_no_content('All scores:')

        accept_confirm { find('.delete_life_list_score').click }

        expect(page).to have_no_content('Highest score:')
        expect(MachineScoreXref.count).to eq(0)

        accept_confirm { find('.remove_life_list_form button').click }

        expect(page).to have_no_css('.life_list_entry')
        expect(UserMachineXref.count).to eq(0)
      end

      it "does not show the buttons on someone else's profile" do
        login(FactoryBot.create(:user))
        visit "/users/#{@user.id}/profile"

        expect(page).to have_content('Highest score: 2,000,000')
        expect(page).to have_no_css('.edit_life_list_score, .delete_life_list_score')
      end
    end

    it 'flags machines already on your life list in the add-machine dropdown' do
      machine_on_list = FactoryBot.create(:machine, name: 'Machine On List')
      machine_not_on_list = FactoryBot.create(:machine, name: 'Machine Not On List')
      FactoryBot.create(:user_machine_xref, user: @user, machine: machine_on_list)

      visit "/users/#{@user.id}/profile"

      page.find('#life_list_machine_select + .select2-container .select2-selection').click
      page.find('#life_list_machine_select + .select2-container .select2-search__field').set('Machine')

      on_list_option = page.find('.select2-results__option', text: 'Machine On List')
      expect(on_list_option).to have_css('.life_list_toast_icon')
      expect(on_list_option['aria-disabled']).to eq('true')

      not_on_list_option = page.find('.select2-results__option', text: 'Machine Not On List')
      expect(not_on_list_option).to have_no_css('.life_list_toast_icon')
      expect(not_on_list_option['aria-disabled']).to_not eq('true')
    end

    it 'Only lets you edit your own account' do
      not_your_user = FactoryBot.create(:user)

      login(@user)
      visit "/users/#{@user.id}/profile"

      expect(page).to have_content('Update Email / Update Password / Delete Account')

      visit "/users/#{not_your_user.id}/profile"

      expect(page).to_not have_content('Update Email / Update Password / Delete Account')
    end
  end
  describe 'update_user_flag', type: :feature, js: true do
    before(:each) do
      @user = FactoryBot.create(:user, username: 'ssw', email: 'ssw@yeah.test', created_at: '02/02/2016')
      login(@user)
    end
    it 'validates user flag' do
      @user.flag = 'us-ca'
      expect(@user).to be_valid
      expect { @user.save }.to_not raise_error

      @user.flag = 'yyy'
      expect(@user).to_not be_valid
    end
  end
end
