require 'spec_helper'

describe LocationsController do
  before(:each) do
    @region = FactoryBot.create(:region, name: 'portland', full_name: 'portland', lat: 1, lon: 2, motd: 'This is a MOTD', n_search_no: 4, should_email_machine_removal: 0)
  end

  describe 'index sort', type: :request do
    it 'sorts region search results by machine count when asked (the list sort toggle)' do
      machine = FactoryBot.create(:machine, name: 'Godzilla')
      few = FactoryBot.create(:location, region: @region, name: 'Aardvark Arcade')
      many = FactoryBot.create(:location, region: @region, name: 'Zebra Bar')
      FactoryBot.create(:location_machine_xref, location: few, machine: machine)
      3.times { FactoryBot.create(:location_machine_xref, location: many, machine: FactoryBot.create(:machine)) }
      FactoryBot.create(:location_machine_xref, location: many, machine: machine)

      list = -> { response.body.split('id="search_results"').last } # past the marker JSON

      get locations_path, params: { region: @region.name, by_machine_id: [ machine.id ] }
      expect(list.call.index('Aardvark Arcade')).to be < list.call.index('Zebra Bar')

      get locations_path, params: { region: @region.name, by_machine_id: [ machine.id ], sort: 'machine_count' }
      expect(list.call.index('Zebra Bar')).to be < list.call.index('Aardvark Arcade')
    end

    it 'sorts by most saved and last updated, with never-updated locations last' do
      machine = FactoryBot.create(:machine)
      old = FactoryBot.create(:location, region: @region, name: 'Aardvark Arcade')
      recent = FactoryBot.create(:location, region: @region, name: 'Middle Bar')
      never = FactoryBot.create(:location, region: @region, name: 'Zebra Bar')
      [ old, recent, never ].each { |l| FactoryBot.create(:location_machine_xref, location: l, machine: machine) }
      old.update_columns(fave_count: 1, date_last_updated: Date.new(2020, 1, 1))
      recent.update_columns(fave_count: 9, date_last_updated: Date.new(2026, 1, 1))
      never.update_columns(fave_count: 0, date_last_updated: nil)

      list = -> { response.body.split('id="search_results"').last }

      get locations_path, params: { region: @region.name, by_machine_id: [ machine.id ], sort: 'fave_count' }
      expect(list.call.index('Middle Bar')).to be < list.call.index('Aardvark Arcade')
      expect(list.call.index('Aardvark Arcade')).to be < list.call.index('Zebra Bar')

      get locations_path, params: { region: @region.name, by_machine_id: [ machine.id ], sort: 'date_last_updated' }
      expect(list.call.index('Middle Bar')).to be < list.call.index('Aardvark Arcade')
      expect(list.call.index('Aardvark Arcade')).to be < list.call.index('Zebra Bar')

      get locations_path, params: { region: @region.name, by_machine_id: [ machine.id ], sort: 'bogus; DROP TABLE locations' }
      expect(list.call.index('Aardvark Arcade')).to be < list.call.index('Middle Bar')
    end
  end

  describe 'add as fave', type: :feature, js: true do
    it "doesn't give you the option unless you're logged in" do
      location = FactoryBot.create(:location, region: @region, name: 'Cleo')

      visit "/#{@region.name}/?by_location_id=" + location.id.to_s

      expect(page).to_not have_selector("#fave_location_#{location.id}")
    end

    it 'toggles between faved and unfaved when clicked' do
      user = FactoryBot.create(:user)
      login(user)

      location = FactoryBot.create(:location, region: @region, name: 'Cleo')
      FactoryBot.create(:user_fave_location, location: location)

      visit "/#{@region.name}/?by_location_id=" + location.id.to_s

      expect(page).to have_selector("#fave_location_img_#{location.id}[src*='heart-outline']")
      expect(page).to have_selector(".location_tools .fave_count", exact_text: '1')

      find("#fave_location_img_#{location.id}").click

      expect(page).to have_selector("#fave_location_img_#{location.id}[src*='heart-filled']")
      expect(page).to have_selector(".location_tools .fave_count", exact_text: '2')
      expect(UserFaveLocation.where(location: location, user: user).size).to eq(1)

      find("#fave_location_img_#{location.id}").click

      expect(page).to have_selector("#fave_location_img_#{location.id}[src*='heart-outline']")
      expect(page).to have_selector(".location_tools .fave_count", exact_text: '1')
      expect(UserFaveLocation.where(location: location, user: user).size).to eq(0)
    end

    it 'toggles from a location card without opening the location' do
      user = FactoryBot.create(:user)
      login(user)

      location = FactoryBot.create(:location, region: @region, name: 'Cleo')
      FactoryBot.create(:location, region: @region, name: 'Sass')

      visit "/#{@region.name}"
      find('#location_search_button').click

      card_heart = "#show_location_detail_location_#{location.id} img.fave_location"
      expect(page).to have_selector("#{card_heart}[src*='heart-outline']")
      expect(page).to have_selector("#show_location_detail_location_#{location.id} .fave_count:empty", visible: :all)

      find(card_heart).click

      expect(page).to have_selector("#{card_heart}[src*='heart-filled']")
      expect(page).to have_selector("#show_location_detail_location_#{location.id} .fave_count", exact_text: '1')
      expect(page).to have_selector("#show_location_detail_location_#{location.id}")
      expect(page).not_to have_selector('#location_detail', visible: true)
      expect(UserFaveLocation.where(location: location, user: user).size).to eq(1)
    end
  end

  describe 'confirm location', type: :feature, js: true do
    before(:each) do
      @operator = FactoryBot.create(:operator, name: "Be Best Pinball")
      @user = FactoryBot.create(:user, username: 'ssw', admin_title: "Administrator", contributor_rank: "Super Mapper", operator: @operator, flag: "us-ca")
      login(@user)
    end

    [ Region.find_by_name('portland'), nil ].each do |region|
      it 'lets you click a button to update the date_last_updated' do
        location = FactoryBot.create(:location, region: region, name: 'Cleo', operator: @operator)

        visit "/#{region ? region.name : 'map'}/?by_location_id=" + location.id.to_s

        sleep 1
        find("#confirm_location_banner_#{location.id}").click
        find('#confirm_modal_confirm_btn').click

        sleep 1

        expect(location.reload.date_last_updated).to eq(Date.today)
        expect(find("#last_updated_location_#{location.id}")).to have_content("Last updated by ssw on #{Time.now.strftime('%b %d, %Y')}")
        expect(URI.parse(page.find_link('ssw')['href']).to_s).to match(%r{/users/#{@user.username}/profile})
        expect(page).to have_selector('.user_admin_container', visible: :visible)
        expect(page).to have_selector('.user_operator_container', visible: :visible)
        expect(page).to have_selector('.rank_icon_SuperMapper', visible: :visible)
        expect(page).to have_selector('.user_flag_container', visible: :visible)
        expect(UserSubmission.count).to eq(1)

        sleep 1
        find("#confirm_location_banner_#{location.id}").click
        find('#confirm_modal_confirm_btn').click

        expect(UserSubmission.count).to eq(1)

        FactoryBot.create(:user_submission, created_at: Time.now, location: location, machine_name: 'Pizza Attack', submission_type: UserSubmission::NEW_LMX_TYPE)

        find("#confirm_location_banner_#{location.id}").click
        find('#confirm_modal_confirm_btn').click

        expect(UserSubmission.count).to eq(2)
      end
    end

    it 'displays no username when it was last updated by a non-user' do
      location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo')

      location.date_last_updated = Date.today
      location.save(validate: false)

      visit '/portland/?by_location_id=' + location.id.to_s

      expect(find("#last_updated_location_#{location.id}")).to have_content("Last updated on #{Time.now.strftime('%b %d, %Y')}")
      expect(page).to_not have_selector('.user_admin_container')
      expect(page).to_not have_selector('.user_operator_container')
      expect(page).to_not have_selector('.rank_icon_SuperMapper')
      expect(page).to_not have_selector('.user_flag_container')
    end

    it 'displays number of edits and distinct users who edited' do
      location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo')
      FactoryBot.create(:user_submission, created_at: Time.now, location: location, machine_name: 'Pizza Attack', user_id: 54, submission_type: UserSubmission::NEW_LMX_TYPE)
      location.update_column(:users_count, 1)
      FactoryBot.create(:user_submission, created_at: Time.now, location: location, machine_name: 'Pizza Attack', user_id: 55, submission_type: UserSubmission::REMOVE_MACHINE_TYPE)
      location.update_column(:users_count, 2)

      location.date_last_updated = Date.today
      location.save(validate: false)

      visit '/portland/?by_location_id=' + location.id.to_s

      expect(find("#last_updated_location_#{location.id}")).to have_content("2 edits by 2 users")
    end
  end

  describe 'operator direct contact icons', type: :feature, js: true do
    it 'shows operator email contact icon if they have opted in and have an email' do
      operator = FactoryBot.create(:operator, name: "Pop Shoveit", email: "pop@shove.it", email_opt_in: true)

      location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo', operator: operator)

      visit '/portland/?by_location_id=' + location.id.to_s

      expect(page).to have_css("img.copy_icon[src*='email-outline']")
    end

    it 'shows operator phone contact icon if they have opted in and have a phone number' do
      operator = FactoryBot.create(:operator, name: "Pop Shoveit", email: "pop@shove.it", email_opt_in: true, phone: "888-999-1111", phone_opt_in: true)

      location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo', operator: operator)

      visit '/portland/?by_location_id=' + location.id.to_s

      expect(page).to have_css("img.copy_icon[src*='phone']")
    end

    it 'does not show operator email contact icon if they have not opted in' do
      operator = FactoryBot.create(:operator, name: "Pop Shoveit", email: "pop@shove.it", email_opt_in: false, phone: "888-999-1111", phone_opt_in: true)

      location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo', operator: operator)

      visit '/portland/?by_location_id=' + location.id.to_s

      expect(page).to_not have_css("img.copy_icon[src*='email-outline']")
    end
  end

  describe 'stale location notice', type: :feature, js: true do
    before(:each) do
    end

    it 'shows stale data notice if location has not been updated in over two years' do
      location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo')

      location.date_last_updated = 3.years.ago
      location.save(validate: false)

      visit '/portland/?by_location_id=' + location.id.to_s

      expect(find("#stale_#{location.id}")).to have_content('No updates in about 3 years. Please help update the listing!')
    end

    it 'hides stale data notice if location has been updated in past two years' do
      location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo')

      location.date_last_updated = Date.today
      location.save(validate: false)

      visit '/portland/?by_location_id=' + location.id.to_s

      expect(page).to_not have_selector("#stale_#{location.id}")
    end
  end

  describe 'zero machines notice', type: :feature, js: true do
    it 'shows an automatic removal notice when the location has no machines' do
      location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo')

      visit '/portland/?by_location_id=' + location.id.to_s

      expect(find("#location_removal_notice_#{location.id}")).to have_content('This location will be automatically removed from the map soon.')
    end

    it 'does not show an automatic removal notice when the location has machines' do
      location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo')
      machine = FactoryBot.create(:machine, name: 'Bawb')
      FactoryBot.create(:location_machine_xref, location: location, machine: machine)

      visit '/portland/?by_location_id=' + location.id.to_s

      expect(page).to_not have_selector("#location_removal_notice_#{location.id}")
    end
  end

  describe 'remove machine - not authed', type: :feature, js: true do
    before(:each) do
      @location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo')
      @machine = FactoryBot.create(:machine, name: 'Bawb')
    end

    it 'removes a machine from a location' do
      FactoryBot.create(:location_machine_xref, location: @location, machine: @machine)

      @location.reload

      sleep 1

      visit '/portland/?by_location_id=' + @location.id.to_s

      sleep 1

      expect(page).to_not have_selector("input#remove_machine_#{LocationMachineXref.where(location_id: @location.id, machine_id: @machine.id).first.id}")
    end
  end

  describe 'life list indicator', type: :feature, js: true do
    before(:each) do
      @location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo')
      @machine = FactoryBot.create(:machine, name: 'Bawb')
      @lmx = FactoryBot.create(:location_machine_xref, location: @location, machine: @machine)
    end

    it 'is not shown to logged out users' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      expect(page).to_not have_selector("#life_list_indicator_lmx_#{@lmx.id}")
    end

    it 'is not shown to logged in users when the machine is not on their life list' do
      login(FactoryBot.create(:user))

      visit '/portland/?by_location_id=' + @location.id.to_s

      expect(page).to_not have_selector("#life_list_indicator_lmx_#{@lmx.id}")
    end

    it 'is shown to logged in users when the machine is on their life list' do
      user = FactoryBot.create(:user)
      FactoryBot.create(:user_machine_xref, user: user, machine: @machine)
      login(user)

      visit '/portland/?by_location_id=' + @location.id.to_s

      expect(page).to have_selector("#life_list_indicator_lmx_#{@lmx.id}")
    end

    it 'appears immediately when adding the machine to your list from machine details, and disappears when removing it' do
      user = FactoryBot.create(:user)
      login(user)

      visit '/portland/?by_location_id=' + @location.id.to_s

      expect(page).to_not have_selector("#life_list_indicator_lmx_#{@lmx.id}")

      page.find("div#machine_tools_lmx_banner_#{@lmx.id}").click

      sleep 1

      find("#life_list_form_#{@lmx.id} button").click

      sleep 1

      expect(page).to have_selector("#life_list_indicator_lmx_#{@lmx.id}")

      find("#remove_life_list_form_#{@lmx.id} input[type=submit]").click
      page.driver.browser.switch_to.alert.accept

      sleep 1

      expect(page).to_not have_selector("#life_list_indicator_lmx_#{@lmx.id}")
    end
  end

  describe 'remove machine', type: :feature, js: true do
    before(:each) do
      @user = FactoryBot.create(:user, id: 1001, username: 'ssw', email: 'ssw@test.test')
      login(@user)

      @location = FactoryBot.create(:location, region_id: @region.id, name: 'Cleo')
      @machine = FactoryBot.create(:machine, name: 'Bawb')
    end

    [ true, false ].each do |region|
      it 'removes a machine from a location' do
        region = region ? @region : nil
        location = FactoryBot.create(:location, name: 'Cleo', city: 'Portland', region: region)

        FactoryBot.create(:location_machine_xref, location: location, machine: @machine)

        visit "/#{region ? region.name : 'map'}/?by_location_id=" + location.id.to_s

        page.accept_confirm do
          click_button 'Remove'
        end

        sleep 1

        expect(LocationMachineXref.all).to eq([])
        expect(LocationMachineXref.unscoped.all.size).to eq(1)
        expect(location.reload.date_last_updated).to eq(Date.today)
        expect(find("#last_updated_location_#{location.id}")).to have_content("Last updated by ssw on #{Time.now.strftime('%b %d, %Y')}")

        expect(UserSubmission.count).to eq(2)
        submission = UserSubmission.second
        expect(submission.submission_type).to eq(UserSubmission::REMOVE_MACHINE_TYPE)

        expect(submission.submission).to eq("Bawb was removed from Cleo in Portland by #{@user.username}")
        expect(submission.user_id).to eq(User.last.id)
        expect(submission.region).to eq(location.region)
      end
    end

    it 'removes a machine from a location - allows you to cancel out of remove' do
      lmx = FactoryBot.create(:location_machine_xref, location: @location, machine: @machine)

      visit '/portland/?by_location_id=' + @location.id.to_s

      page.dismiss_confirm do
        click_button 'Remove'
      end

      sleep 1

      expect(LocationMachineXref.all).to eq([ lmx ])
    end
  end

  describe 'search locations', type: :feature, js: true do
    before(:each) do
    end

    it 'sets title and description appropriately if one location is returned - region' do
      FactoryBot.create(:location, region: @region, name: 'Cleo')

      location = FactoryBot.create(:location, region: @region, name: 'Zelda', street: '1234 Foo St.', city: 'Portland', zip: '97203', id: 212)
      machine = FactoryBot.create(:machine, name: 'Bawb')
      FactoryBot.create(:location_machine_xref, location: location, machine: machine)

      old_style_title = 'portland Pinball Map'
      single_location_title = 'Zelda - portland Pinball Map'
      old_style_description = 'Find local places to play pinball. The portland Pinball Map is a high-quality user-updated pinball locator for all the public pinball machines in your area.'

      visit '/portland'

      sleep 1

      desc_tag = "meta[name=\"description\"][content=\"#{old_style_description}\"]"
      og_desc_tag = "meta[property=\"og:description\"][content=\"#{old_style_description}\"]"
      og_title_tag = "meta[property=\"og:title\"][content=\"#{old_style_title}\"]"

      expect(page.title).to eq(old_style_title)
      expect(page.body).to have_css(desc_tag, visible: :hidden)
      expect(page.body).to have_css(og_title_tag, visible: :hidden)
      expect(page.body).to have_css(og_desc_tag, visible: :hidden)

      fill_in('by_location_name', with: 'Zelda')
      click_on 'location_search_button'

      sleep 1

      og_title_tag = "meta[property=\"og:title\"][content=\"#{single_location_title}\"]"
      expect(page).to have_title(single_location_title)
      expect(page.body).to have_css(desc_tag, visible: :hidden)
      expect(page.body).to have_css(og_desc_tag, visible: :hidden)
      expect(page.body).to have_css(og_title_tag, visible: :hidden)

      visit '/portland?by_location_id=212'

      sleep 1

      expect(page.title).to eq(single_location_title)
      page.find 'meta[name="description"]', visible: false
      expect(page).to have_title(old_style_title)

      click_on 'location_search_button'

      sleep 1

      expect(page.title).to eq(old_style_title)
      page.find 'meta[name="description"]', visible: false
      expect(page).to have_title(old_style_title)
    end

    it 'sets title and description appropriately if one location is returned - regionless' do
      FactoryBot.create(:location, region: nil, name: 'Cleo')

      location = FactoryBot.create(:location, region: nil, name: 'Zelda', street: '1234 Foo St.', city: 'Portland', zip: '97203', id: 212)
      machine = FactoryBot.create(:machine, name: 'Bawb')
      FactoryBot.create(:location_machine_xref, location: location, machine: machine)

      old_style_title = 'Pinball Map'
      single_location_title = 'Zelda - Pinball Map'
      old_style_description = 'Find local places to play pinball. The Pinball Map is a high-quality user-updated pinball locator for all the public pinball machines in your area.'

      visit '/map'

      sleep 1

      desc_tag = "meta[name=\"description\"][content=\"#{old_style_description}\"]"
      og_desc_tag = "meta[property=\"og:description\"][content=\"#{old_style_description}\"]"
      og_title_tag = "meta[property=\"og:title\"][content=\"#{old_style_title}\"]"

      expect(page.title).to eq(old_style_title)
      expect(page.body).to have_css(desc_tag, visible: :hidden)
      expect(page.body).to have_css(og_title_tag, visible: :hidden)
      expect(page.body).to have_css(og_desc_tag, visible: :hidden)

      fill_in('address', with: 'Zelda')
      click_on 'location_search_button'

      sleep 1

      og_title_tag = "meta[property=\"og:title\"][content=\"#{single_location_title}\"]"
      expect(page).to have_title(single_location_title)
      expect(page.body).to have_css(desc_tag, visible: :hidden)
      expect(page.body).to have_css(og_desc_tag, visible: :hidden)

      visit '/map?by_location_id=212'

      sleep 1

      expect(page.title).to eq(single_location_title)
      page.find 'meta[name="description"]', visible: false

      fill_in('address', with: '')
      click_on 'location_search_button'

      sleep 1

      expect(page.title).to eq(old_style_title)
      page.find 'meta[name="description"]', visible: false
      expect(page).to have_title(old_style_title)
    end

    it 'displays the number of locations returned in a search' do
      FactoryBot.create(:location, region: @region, name: 'Cleo')
      FactoryBot.create(:location, region: @region, name: 'Zelda')

      visit '/portland'

      click_on 'location_search_button'

      within('div#search_results_count') do
        expect(page).to have_content('2 locations')
      end
    end

    it 'displays a max of 5 machines per location when multiple locations in results' do
      cleo = FactoryBot.create(:location, id: 51, region: @region, name: 'Cleo')
      zelda = FactoryBot.create(:location, id: 61, region: @region, name: 'Zelda')

      5.times do |index|
        FactoryBot.create(:location_machine_xref, machine: FactoryBot.create(:machine, id: 1111 + index, name: 'machine ' + index.to_s), location: cleo)
      end

      25.times do |index|
        FactoryBot.create(:location_machine_xref, machine: FactoryBot.create(:machine, id: 2222 + index, name: 'machine ' + index.to_s), location: zelda)
      end

      visit '/portland'

      click_on 'location_search_button'

      within('div#show_location_detail_location_61') do
        expect(page).to have_content('plus 20 more machines')
      end
    end

    it 'does not show life list progress to logged out users' do
      cleo = FactoryBot.create(:location, id: 71, region: @region, name: 'Cleo')
      FactoryBot.create(:location, id: 72, region: @region, name: 'Zelda')
      FactoryBot.create(:location_machine_xref, machine: FactoryBot.create(:machine, id: 8811, name: 'Bawb'), location: cleo)

      visit '/portland'

      click_on 'location_search_button'

      within('div#show_location_detail_location_71') do
        expect(page).to_not have_content('in your Life List')
      end
    end

    it 'does not show life list progress to logged in users with an empty life list' do
      user = FactoryBot.create(:user)
      login(user)

      cleo = FactoryBot.create(:location, id: 73, region: @region, name: 'Cleo')
      FactoryBot.create(:location, id: 74, region: @region, name: 'Zelda')
      FactoryBot.create(:location_machine_xref, machine: FactoryBot.create(:machine, id: 8821, name: 'Bawb'), location: cleo)

      visit '/portland'

      click_on 'location_search_button'

      within('div#show_location_detail_location_73') do
        expect(page).to_not have_content('in your Life List')
      end
    end

    it 'shows how many machines at the location are not in the life list of logged in users with a non-empty life list' do
      user = FactoryBot.create(:user)

      cleo = FactoryBot.create(:location, id: 75, region: @region, name: 'Cleo')
      FactoryBot.create(:location, id: 76, region: @region, name: 'Zelda')
      on_list_machine = FactoryBot.create(:machine, id: 8831, name: 'Bawb')
      not_on_list_machine = FactoryBot.create(:machine, id: 8832, name: 'Barb')
      FactoryBot.create(:location_machine_xref, machine: on_list_machine, location: cleo)
      FactoryBot.create(:location_machine_xref, machine: not_on_list_machine, location: cleo)
      FactoryBot.create(:user_machine_xref, user: user, machine: on_list_machine)

      login(user)

      visit '/portland'

      click_on 'location_search_button'

      within('div#show_location_detail_location_75') do
        expect(page).to have_content('1 not in list')
      end
    end

    it 'hides the not-in-list count when every machine at the location is already in the life list' do
      user = FactoryBot.create(:user)

      cleo = FactoryBot.create(:location, id: 77, region: @region, name: 'Cleo')
      FactoryBot.create(:location, id: 78, region: @region, name: 'Zelda')
      on_list_machine = FactoryBot.create(:machine, id: 8841, name: 'Bawb')
      FactoryBot.create(:location_machine_xref, machine: on_list_machine, location: cleo)
      FactoryBot.create(:user_machine_xref, user: user, machine: on_list_machine)

      login(user)

      visit '/portland'

      click_on 'location_search_button'

      within('div#show_location_detail_location_77') do
        expect(page).to_not have_content('not in list')
      end
    end

    it 'shows numbers of machines at location' do
      cleo = FactoryBot.create(:location, id: 53, region: @region, name: 'Cleo')

      5.times do |index|
        FactoryBot.create(:location_machine_xref, machine: FactoryBot.create(:machine, id: 1311 + index, name: 'machine ' + index.to_s), location: cleo)
      end
      FactoryBot.create(:location_machine_xref, deleted_at: Time.current, machine: FactoryBot.create(:machine, id: 11400, name: 'machine bro'), location: cleo)

      visit '/portland'

      fill_in('by_location_name', with: 'Cleo')
      select('Cleo', from: 'by_location_id')

      click_on 'location_search_button'

      within('div.lmx_count') do
        expect(page).to have_content('5 machines')
      end
    end

    it 'handles missing zip or state fields' do
      FactoryBot.create(:location, id: 63, name: 'Cleo', street: '123 Meow St', zip: '90210')
      FactoryBot.create(:location, id: 64, name: 'Cleo', street: '123 Meow St', state: 'OR')
      FactoryBot.create(:location, id: 65, name: 'Cleo', street: '123 Meow St')

      visit '/map?by_location_id=63'

      expect(page).to have_content('Cleo')

      visit '/map?by_location_id=64'

      expect(page).to have_content('Cleo')

      visit '/map?by_location_id=65'

      expect(page).to have_content('Cleo')
    end

    it 'favors by_location_name when search by both by_location_id and by_location_name' do
      FactoryBot.create(:location, region: @region, name: 'Cleo')
      FactoryBot.create(:location, region: @region, name: 'Zelda')

      visit '/portland'

      fill_in('by_location_name', with: 'Zelda')
      select('Cleo', from: 'by_location_id')

      click_on 'location_search_button'

      within('div#search_results') do
        expect(page).to have_content('Zelda')
      end
    end

    it 'does not display region name in a region map search' do
      pdx_location = FactoryBot.create(:location, region: @region, name: 'Cleo')

      visit '/portland'

      click_on 'location_search_button'

      within('div#search_results') do
        expect(page).to have_content('Cleo')
        expect(page).to_not have_content('Region: portland')
      end

      visit '/portland/?by_location_id=' + pdx_location.id.to_s

      within('div#search_results') do
        expect(page).to have_content('Cleo')
        expect(page).to_not have_content('Region: portland')
      end
    end

    it 'displays a location not found message instead of the ocean' do
      visit '/portland/?by_location_id=-1'

      expect(page).to have_content("No results in the current map view.\nZoom out - move the map - change your filters - try again.")
    end
  end

  describe 'all_ages and payment_type badges', type: :feature, js: true do
    it 'shows the All Ages badge for Yes and At Times, but not for blank or No' do
      yes_location = FactoryBot.create(:location, id: 91, region: @region, name: 'Yes Location', all_ages: 'Yes')
      at_times_location = FactoryBot.create(:location, id: 93, region: @region, name: 'At Times Location', all_ages: 'At Times')
      blank_location = FactoryBot.create(:location, id: 94, region: @region, name: 'Blank Location')
      not_all_ages_location = FactoryBot.create(:location, id: 97, region: @region, name: 'Data Mgmt Location', all_ages: 'No')

      visit '/portland'
      click_on 'location_search_button'

      within('div#show_location_detail_location_91') do
        expect(page).to have_content('All Ages')
        expect(page).to_not have_content('All Ages At Times')
      end
      within('div#show_location_detail_location_93') do
        expect(page).to have_content('All Ages At Times')
      end
      within('div#show_location_detail_location_94') do
        expect(page).to_not have_content('All Ages')
      end
      within('div#show_location_detail_location_97') do
        expect(page).to_not have_content('All Ages')
      end
    end

    it 'shows the payment type value when present, with no label prefix, but not for No' do
      free_play_location = FactoryBot.create(:location, id: 95, region: @region, name: 'Free Play Location', payment_type: 'Free Play')
      blank_location = FactoryBot.create(:location, id: 96, region: @region, name: 'Blank Payment Location')
      not_free_play_location = FactoryBot.create(:location, id: 98, region: @region, name: 'Data Mgmt Payment Location', payment_type: 'No')

      visit '/portland'
      click_on 'location_search_button'

      within('div#show_location_detail_location_95') do
        expect(page).to have_content('Free Play')
      end
      within('div#show_location_detail_location_96') do
        expect(page).to_not have_content('Free Play')
      end
      within('div#show_location_detail_location_98') do
        expect(page).to_not have_content('Free Play')
      end
    end
  end

  describe 'initial search by passed in param', type: :feature, js: true do
    before(:each) do
      @type = FactoryBot.create(:location_type, name: 'Bar')
      @zone = FactoryBot.create(:zone, region: @region, name: 'DT')
      @operator = FactoryBot.create(:operator, region: @region, name: 'Quarterworld')
      @location = FactoryBot.create(:location, region: @region, city: 'Portland', name: 'Cleo', zone: @zone, location_type: @type, operator: @operator)
      @machine = FactoryBot.create(:machine, name: 'Barb', ipdb_id: 777, opdb_id: 'b33f')
      FactoryBot.create(:location_machine_xref, location: @location, machine: @machine)

      FactoryBot.create(:location, region: @region, name: 'Sass', city: 'Beaverton')
    end

    it 'shows pagination if greater than 50 locations in results' do
      51.times do |index|
        FactoryBot.create(:location, id: 56789 + index, name: 'Sass Barn ' + index.to_s)
        FactoryBot.create(:location_machine_xref, location_id: 56789 + index, machine: @machine)
      end

      visit '/map/?by_machine_id=' + @machine.id.to_s

      sleep 1

      expect(page.body).to have_css('#next_link', visible: true)

      within('#next_link') { click_link('2') }

      sleep 1

      expect(find('#search_results')).to have_content('Sass Barn 9') # because 9 comes after 50
    end

    it 'by_city_id' do
      visit '/portland/?by_city_id=' + @location.city

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'by_operator_id' do
      visit '/portland/?by_operator_id=' + @location.operator_id.to_s

      sleep 1

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'by_machine_group_id' do
      machine_group = FactoryBot.create(:machine_group, id: 1001, name: 'Sass')
      sass_reg_ed = FactoryBot.create(:machine, name: 'Sass Reg Ed', machine_group_id: 1001)
      sass_tourn_ed = FactoryBot.create(:machine, name: 'Sass Tournament Ed', machine_group_id: 1001)
      machine_group_location = FactoryBot.create(:location, region: @region)

      FactoryBot.create(:location_machine_xref, location: machine_group_location, machine: sass_reg_ed)
      FactoryBot.create(:location_machine_xref, location: machine_group_location, machine: sass_tourn_ed)

      visit '/portland/?by_machine_group_id=' + machine_group.id.to_s

      expect(find('#search_results')).to have_content('Sass Reg Ed')
      expect(find('#search_results')).to have_content('Sass Tournament Ed')
      expect(find('#search_results')).to_not have_content('Barb')
    end

    it 'by_machine_single_id' do
      sass_reg_ed = FactoryBot.create(:machine, name: 'Sass Reg Ed', machine_group_id: 1001)
      sass_tourn_ed = FactoryBot.create(:machine, name: 'Sass Tournament Ed', machine_group_id: 1001)
      machine_group_location = FactoryBot.create(:location, region: @region)
      machine_group_location2 = FactoryBot.create(:location, region: @region)

      FactoryBot.create(:location_machine_xref, location: machine_group_location, machine: sass_reg_ed)
      FactoryBot.create(:location_machine_xref, location: machine_group_location2, machine: sass_tourn_ed)

      visit '/portland/?by_machine_single_id=' + sass_reg_ed.id.to_s

      expect(find('#search_results')).to have_content('Sass Reg Ed')
      expect(find('#search_results')).to_not have_content('Sass Tournament Ed')
      expect(find('#search_results')).to_not have_content('Barb')
    end

    it 'by_location_id' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'by_location_id -- multiple ids' do
      other_location = FactoryBot.create(:location, region: @region, name: 'Zelda')

      visit '/portland/?by_location_id[]=' + @location.id.to_s + '&by_location_id[]=' + other_location.id.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to have_content('Zelda')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'sanitizes integer params' do
      visit '/portland/?by_location_id=' + 'ffff' + @location.id.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'by_zone_id' do
      visit '/portland/?by_zone_id=' + @zone.id.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'by_zone_id -- multiple ids' do
      other_zone = FactoryBot.create(:zone, name: 'NE')
      FactoryBot.create(:location, region: @region, name: 'Zelda', zone: other_zone)
      visit '/portland/?by_zone_id[]=' + @zone.id.to_s + '&by_zone_id[]=' + other_zone.id.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to have_content('Zelda')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'by_type_id' do
      visit '/portland/?by_type_id=' + @type.id.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'by_type_id -- multiple ids' do
      other_type = FactoryBot.create(:location_type, name: 'PUB')
      FactoryBot.create(:location, region: @region, name: 'Zelda', location_type: other_type)

      visit '/portland/?by_type_id[]=' + @type.id.to_s + '&by_type_id[]=' + other_type.id.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to have_content('Zelda')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'by_ipdb_id' do
      visit '/portland/?by_ipdb_id=' + @machine.ipdb_id.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'by_opdb_id' do
      visit '/portland/?by_opdb_id=' + @machine.opdb_id.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'by_machine_id' do
      visit '/portland/?by_machine_id=' + @machine.id.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    it 'by_machine_id -- multiple ids' do
      other_machine = FactoryBot.create(:machine, name: 'Cool')
      other_location = FactoryBot.create(:location, region: @region, name: 'Zelda')
      FactoryBot.create(:location_machine_xref, location: other_location, machine: other_machine)

      visit '/portland/?by_machine_id[]=' + @machine.id.to_s + '&by_machine_id[]=' + other_machine.id.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to have_content('Zelda')
      expect(find('#search_results')).to_not have_content('Sass')
    end

    # A city link frames its matches, then lists everything in that view, so
    # these keep matches and non-matches apart (and away from the fixtures above)
    it 'by_city_name alone includes all locations with that city value regardless of state' do
      location = FactoryBot.create(:location, city: 'McGannyville', state: 'CA', name: 'Cleo', lat: 30, lon: -90)
      FactoryBot.create(:location, city: 'McGannyville', state: '', name: 'Sass', lat: 30, lon: -90)
      FactoryBot.create(:location, city: 'McGannyville', state: 'TX', name: 'Jolene', lat: 30, lon: -90)
      FactoryBot.create(:location, city: 'Weakerton', state: 'OR', name: 'Plover', lat: 40, lon: -100)

      visit '/map/?by_city_name=' + location.city.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to have_content('Sass')
      expect(find('#search_results')).to have_content('Jolene')
      expect(find('#search_results')).to_not have_content('Plover')
    end

    it 'by_city_name with by_state_name does not include locations that match city but not state' do
      location = FactoryBot.create(:location, city: 'McGannyville', state: 'CA', name: 'Cleo', lat: 30, lon: -90)
      FactoryBot.create(:location, city: 'McGannyville', state: '', name: 'Sass', lat: 40, lon: -100)
      FactoryBot.create(:location, city: 'McGannyville', state: 'TX', name: 'Jolene', lat: 40, lon: -100)
      FactoryBot.create(:location, city: 'Weakerton', state: 'OR', name: 'Plover', lat: 40, lon: -100)

      visit '/map/?by_city_name=' + location.city.to_s + '&by_state_name=' + location.state.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Sass')
      expect(find('#search_results')).to_not have_content('Jolene')
      expect(find('#search_results')).to_not have_content('Plover')
    end

    it 'a city link also shows other locations within the framed view, like a city search from the form' do
      FactoryBot.create(:location, region: nil, city: 'Rivertown', state: 'OR', name: 'North Rivertown', lat: 45.60, lon: -122.80)
      FactoryBot.create(:location, region: nil, city: 'Rivertown', state: 'OR', name: 'East Rivertown', lat: 45.45, lon: -122.55)
      FactoryBot.create(:location, region: nil, city: 'Beaverton', state: 'OR', name: 'In Between', lat: 45.50, lon: -122.70)
      FactoryBot.create(:location, region: nil, city: 'Seattle', state: 'WA', name: 'Far Away', lat: 47.61, lon: -122.34)

      visit '/map/?by_city_name=Rivertown&by_state_name=OR'

      expect(find('#search_results')).to have_content('In Between')
      expect(find('#search_results')).to have_content('North Rivertown')
      expect(find('#search_results')).to have_content('East Rivertown')
      expect(find('#search_results')).to have_no_content('Far Away')
    end

    it 'by_state_name alone includes all locations with that state value' do
      location = FactoryBot.create(:location, region: @region, city: 'McGannyville', state: 'CA', name: 'Cleo')
      FactoryBot.create(:location, city: 'Weakerton', state: 'CA', name: 'Plover')
      FactoryBot.create(:location, city: 'Portland', state: 'OR', name: 'Sass')

      visit '/map/?by_state_name=' + location.state.to_s

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Sass')
      expect(find('#search_results')).to have_content('Plover')
    end

    it 'by_city_no_state only includes locations that do not have a state value' do
      FactoryBot.create(:location, city: 'McGannyville', state: 'CA', name: 'Cleo', lat: 40, lon: -100)
      location = FactoryBot.create(:location, city: 'McGannyville', state: '', name: 'Sass', lat: 30, lon: -90)
      FactoryBot.create(:location, city: 'McGannyville', state: 'TX', name: 'Jolene', lat: 40, lon: -100)
      FactoryBot.create(:location, city: 'Weakerton', state: 'OR', name: 'Plover', lat: 40, lon: -100)

      visit '/map/?by_city_no_state=' + location.city.to_s

      expect(find('#search_results')).to_not have_content('Cleo')
      expect(find('#search_results')).to have_content('Sass')
      expect(find('#search_results')).to_not have_content('Jolene')
      expect(find('#search_results')).to_not have_content('Plover')
    end

    it 'by_country only includes locations from that country' do
      FactoryBot.create(:location, city: 'Americaville', state: 'CA', country: 'US', name: 'Cleo')
      FactoryBot.create(:location, city: 'Canadatown', state: 'MB', country: 'CA', name: 'Jolene')

      visit '/map/?by_country=US'

      expect(find('#search_results')).to have_content('Cleo')
      expect(find('#search_results')).to_not have_content('Jolene')
    end

    it 'by_ic_active' do
      FactoryBot.create(:location, city: 'McGannyville', state: 'TX', name: 'Jolene', ic_active: true)
      FactoryBot.create(:location, city: 'Weakerton', state: 'OR', name: 'Plover', ic_active: false)

      visit '/map/?by_ic_active=true'

      expect(find('#search_results')).to have_content('McGannyville')
      expect(find('#search_results')).to_not have_content('Weakerton')
    end

    it 'by_all_ages loads results on a direct URL visit, including At Times-tagged locations' do
      FactoryBot.create(:location, city: 'McGannyville', state: 'TX', name: 'Jolene', all_ages: 'Yes')
      FactoryBot.create(:location, city: 'Someplace', state: 'CA', name: 'Sassafras', all_ages: 'At Times')
      FactoryBot.create(:location, city: 'Weakerton', state: 'OR', name: 'Plover')

      visit '/map/?by_all_ages=Yes'

      expect(find('#search_results')).to have_content('McGannyville')
      expect(find('#search_results')).to have_content('Someplace')
      expect(find('#search_results')).to_not have_content('Weakerton')
    end

    it 'by_payment_type loads results on a direct URL visit' do
      FactoryBot.create(:location, city: 'McGannyville', state: 'TX', name: 'Jolene', payment_type: 'Free Play')
      FactoryBot.create(:location, city: 'Weakerton', state: 'OR', name: 'Plover')

      visit '/map/?by_payment_type=Free+Play'

      expect(find('#search_results')).to have_content('McGannyville')
      expect(find('#search_results')).to_not have_content('Weakerton')
    end

    it 'still loads the map, showing no results, when given a bogus by_all_ages or by_payment_type value' do
      FactoryBot.create(:location, city: 'McGannyville', state: 'TX', name: 'Jolene', all_ages: 'Yes')

      visit '/map/?by_all_ages=bogus'

      expect(page).to have_content('No results in the current map view.')

      visit '/map/?by_payment_type=bogus'

      expect(page).to have_content('No results in the current map view.')
    end

    it 'by_is_stern_army' do
      FactoryBot.create(:location, city: 'McGannyville', state: 'TX', name: 'Jolene', is_stern_army: true)
      FactoryBot.create(:location, city: 'Weakerton', state: 'OR', name: 'Plover', is_stern_army: false)

      visit '/map/?by_is_stern_army=true'

      expect(find('#search_results')).to have_content('McGannyville')
      expect(find('#search_results')).to_not have_content('Weakerton')
    end

    it 'by_machine_type' do
      machine1 = FactoryBot.create(:machine, name: 'Cool', machine_type: 'em')
      machine2 = FactoryBot.create(:machine, name: 'Uncool', machine_type: 'ss')
      location1 = FactoryBot.create(:location, region: nil, name: 'Satch Hut')
      location2 = FactoryBot.create(:location, region: nil, name: 'Polly Barn')
      FactoryBot.create(:location_machine_xref, location: location1, machine: machine1)
      FactoryBot.create(:location_machine_xref, location: location2, machine: machine2)

      visit '/map/?by_machine_type=em'

      expect(find('#search_results')).to have_content('Satch Hut')
      expect(find('#search_results')).to_not have_content('Polly Barn')
    end

    it 'by_machine_display' do
      machine1 = FactoryBot.create(:machine, name: 'Cool', machine_display: 'reels')
      machine2 = FactoryBot.create(:machine, name: 'Uncool', machine_display: 'alphanumeric')
      location1 = FactoryBot.create(:location, region: nil, name: 'Satch Hut')
      location2 = FactoryBot.create(:location, region: nil, name: 'Polly Barn')
      FactoryBot.create(:location_machine_xref, location: location1, machine: machine1)
      FactoryBot.create(:location_machine_xref, location: location2, machine: machine2)

      visit '/map/?by_machine_display=reels'

      expect(find('#search_results')).to have_content('Satch Hut')
      expect(find('#search_results')).to_not have_content('Polly Barn')
    end

    it 'by_machine_year_gte' do
      machine1 = FactoryBot.create(:machine, name: 'Cool', year: 2010)
      machine2 = FactoryBot.create(:machine, name: 'Uncool', year: 1990)
      location1 = FactoryBot.create(:location, region: nil, name: 'Satch Hut')
      location2 = FactoryBot.create(:location, region: nil, name: 'Polly Barn')
      FactoryBot.create(:location_machine_xref, location: location1, machine: machine1)
      FactoryBot.create(:location_machine_xref, location: location2, machine: machine2)

      visit '/map/?by_machine_year_gte=2000'

      expect(find('#search_results')).to have_content('Satch Hut')
      expect(find('#search_results')).to_not have_content('Polly Barn')
    end

    it 'by_machine_year_lte' do
      machine1 = FactoryBot.create(:machine, name: 'Cool', year: 1990)
      machine2 = FactoryBot.create(:machine, name: 'Uncool', year: 2010)
      location1 = FactoryBot.create(:location, region: nil, name: 'Satch Hut')
      location2 = FactoryBot.create(:location, region: nil, name: 'Polly Barn')
      FactoryBot.create(:location_machine_xref, location: location1, machine: machine1)
      FactoryBot.create(:location_machine_xref, location: location2, machine: machine2)

      visit '/map/?by_machine_year_lte=2000'

      expect(find('#search_results')).to have_content('Satch Hut')
      expect(find('#search_results')).to_not have_content('Polly Barn')
    end

    it 'combined by_machine_year_gte and by_machine_year_lte' do
      machine1 = FactoryBot.create(:machine, name: 'In range', year: 1995)
      machine2 = FactoryBot.create(:machine, name: 'Too old', year: 1979)
      machine3 = FactoryBot.create(:machine, name: 'Too new', year: 2010)
      location1 = FactoryBot.create(:location, region: nil, name: 'Satch Hut')
      location2 = FactoryBot.create(:location, region: nil, name: 'Polly Barn')
      location3 = FactoryBot.create(:location, region: nil, name: 'Gretchen Hall')
      FactoryBot.create(:location_machine_xref, location: location1, machine: machine1)
      FactoryBot.create(:location_machine_xref, location: location2, machine: machine2)
      FactoryBot.create(:location_machine_xref, location: location3, machine: machine3)

      visit '/map/?by_machine_year_gte=1980&by_machine_year_lte=1999'

      expect(find('#search_results')).to have_content('Satch Hut')
      expect(find('#search_results')).to_not have_content('Polly Barn')
      expect(find('#search_results')).to_not have_content('Gretchen Hall')
    end

    it 'by manufacturer' do
      machine1 = FactoryBot.create(:machine, name: 'Cool', manufacturer: 'Stern')
      machine2 = FactoryBot.create(:machine, name: 'Uncool', manufacturer: 'Gottlieb')
      location1 = FactoryBot.create(:location, region: nil, name: 'Satch Hut')
      location2 = FactoryBot.create(:location, region: nil, name: 'Polly Barn')
      FactoryBot.create(:location_machine_xref, location: location1, machine: machine1)
      FactoryBot.create(:location_machine_xref, location: location2, machine: machine2)

      visit '/map/?manufacturer=Stern'

      expect(find('#search_results')).to have_content('Satch Hut')
      expect(find('#search_results')).to_not have_content('Polly Barn')
    end

    it 'respects a region param and loads all region locations on initial load' do
      regionless_location = FactoryBot.create(:location, region: nil, name: 'Regionless place')
      FactoryBot.create(:location_machine_xref, location: regionless_location, machine: @machine)

      visit "/map?by_machine_id=#{@machine.id}"

      sleep 1

      expect(find('#search_results')).to have_content('Regionless place')
      expect(find('#search_results')).to have_content('Cleo')

      visit "/portland?region=portland&by_machine_id=#{@machine.id}"

      sleep 1

      expect(find('#search_results')).to_not have_content('Regionless place')
      expect(find('#search_results')).to have_content('Cleo')

      sleep 1

      visit '/portland'

      sleep 1

      expect(find('#search_results')).to_not have_content('Regionless place')
      expect(find('#search_results')).to have_content('Cleo')
    end
  end

  describe 'recent_activity', type: :feature, js: true do
    before(:each) do
      @operator = FactoryBot.create(:operator, name: "Be Best Pinball")
      @location = FactoryBot.create(:location, name: 'Cleo', city: 'Townville', operator: @operator)
      @user = FactoryBot.create(:user, id: 789, username: 'pbm', admin_title: "Administrator", contributor_rank: "Super Mapper", operator: @operator, flag: "us-ca")
      @location2 = FactoryBot.create(:location, name: 'Sassimo', operator: @operator)
    end
    it 'returns a list of recent activity at the location' do
      FactoryBot.create(:user_submission, created_at: '2022-01-02', location: @location, user_name: 'ssw', submission_type: UserSubmission::ADD_LOCATION_TYPE, submission: 'New location added')
      FactoryBot.create(:user_submission, created_at: '2022-01-02', location: @location, user_name: 'ssw', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_LMX_TYPE, submission: 'machine added by ssw')
      FactoryBot.create(:user_submission, created_at: '2022-01-03', location: @location, user_name: 'ssw', machine_name: 'Pizza Attack', submission_type: UserSubmission::REMOVE_MACHINE_TYPE, submission: 'machine removed by ssw')
      FactoryBot.create(:user_submission, created_at: '2022-01-04', location: @location, user: @user, user_name: 'pbm', comment: 'be best', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_CONDITION_TYPE, submission: 'plays great')
      FactoryBot.create(:user_submission, created_at: '2022-01-05', location: @location, user_name: 'ssw', submission_type: UserSubmission::CONFIRM_LOCATION_TYPE, submission: 'location confirmed')
      FactoryBot.create(:user_submission, created_at: '2022-01-06', location: @location, user_id: 14, user_name: 'ssw', high_score: '2222', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_SCORE_TYPE, submission: 'score added by ssw')
      FactoryBot.create(:user_submission, created_at: '2022-01-02', location: @location2, machine_name: 'Jolene Zone', submission_type: UserSubmission::REMOVE_MACHINE_TYPE, submission: 'machine removed by pbm')
      FactoryBot.create(:user_submission, created_at: '2022-01-06', location: @location, user_name: 'ssw', comment: 'hello there', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_CONDITION_TYPE, deleted_at: '2022-01-06', submission: 'bad shape')

      visit '/map/?by_location_id=' + @location.id.to_s

      find("#recent_location_activity_location_banner_#{@location.id}").click
      sleep(0.5)

      expect(find('.recent_location_activity_location')).to have_content('New location added')
      expect(find('.recent_location_activity_location')).to have_content('added')
      expect(find('.recent_location_activity_location')).to have_content('removed')
      expect(find('.recent_location_activity_location')).to_not have_content('2,222')
      expect(find('.recent_location_activity_location')).to_not have_content('hello there')
      expect(find('.recent_location_activity_location')).to have_content('confirmed')
      expect(find('.recent_location_activity_location')).to have_content('be best')
      expect(find('.recent_location_activity_location')).to_not have_content('Jolene Zone')
      expect(page).to have_selector('.recent_location_activity_location .user_admin_container', visible: :visible)
      expect(page).to have_selector('.recent_location_activity_location .user_operator_container', visible: :visible)
      expect(page).to have_selector('.recent_location_activity_location .rank_icon_SuperMapper', visible: :visible)
      expect(page).to have_selector('.recent_location_activity_location .user_flag_container')
    end

    it 'shows only your own scores' do
      other_user = FactoryBot.create(:user, username: 'other', email: 'other@pinballmap.test')
      FactoryBot.create(:user_submission, created_at: '2022-01-06', location: @location, user: other_user, user_name: 'other', high_score: '4444', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_SCORE_TYPE, submission: 'score added by other')
      FactoryBot.create(:user_submission, created_at: '2022-01-06', location: @location, user: @user, user_name: 'pbm', high_score: '3333', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_SCORE_TYPE, submission: 'score added by pbm')

      login(@user)
      visit '/map/?by_location_id=' + @location.id.to_s

      find("#recent_location_activity_location_banner_#{@location.id}").click
      sleep(0.5)

      expect(find('.recent_location_activity_location')).to_not have_content('4,444')
      expect(find('.recent_location_activity_location')).to have_content('3,333')
    end

    it 'has pagination if greater than 50 items' do
      51.times do |index|
        FactoryBot.create(:user_submission, id: 5678 + index, created_at: "2020-01-#{index + 1}", location: @location, user_name: 'ssw', comment: 'Comment Number ' + index.to_s, machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_CONDITION_TYPE, submission: 'plays bountiful')
      end

      visit '/map/?by_location_id=' + @location.id.to_s

      find("#recent_location_activity_location_banner_#{@location.id}").click
      sleep(0.5)

      expect(find('.recent_location_activity_location')).to have_content('Comment Number')

      expect(page.body).to have_css('#next_link', visible: true)

      click_link('2')

      sleep 1

      expect(find('.recent_location_activity_location')).to have_content('Comment Number 0')
    end
  end

  describe 'update_metadata', type: :feature, js: true do
    before(:each) do
      @user = FactoryBot.create(:user, username: 'ssw')
      login(@user)

      @location = FactoryBot.create(:location, region: @region, name: 'Cleo')
    end

    it 'regioned page: only allows you to pick regionless operators or operators in your region' do
      FactoryBot.create(:operator, region: nil, name: 'Regionless operator')
      FactoryBot.create(:operator, region: @region, name: 'Quarterworld')

      FactoryBot.create(:operator, region: FactoryBot.create(:region, name: 'la'), name: 'Other region operator')

      visit '/portland/?by_location_id=' + @location.id.to_s

      find('.meta_image').click
      expect(page).to have_select("new_operator", with_options: [ 'Quarterworld', 'Regionless operator' ])
    end

    it 'regionless page: lets you pick any operator' do
      FactoryBot.create(:operator, region: nil, name: 'Regionless operator')
      FactoryBot.create(:operator, region: @region, name: 'Quarterworld')
      FactoryBot.create(:operator, region: FactoryBot.create(:region, name: 'la'), name: 'Other region operator')

      regionless_location = FactoryBot.create(:location, region: nil, name: 'Regionless')

      visit '/map/?by_location_id=' + regionless_location.id.to_s

      find('.meta_image').click
      expect(page).to have_select("new_operator", with_options: [ 'Other region operator', 'Quarterworld', 'Regionless operator' ])
    end

    it 'does not save data if any formats are invalid - website and phone' do
      o = FactoryBot.create(:operator, region: @location.region, name: 'Quarterworld')

      visit '/portland/?by_location_id=' + @location.id.to_s

      find('.meta_image').click
      fill_in('new_phone', with: 'THIS IS INVALID')
      fill_in('new_website', with: 'http://www.pinballmap.com')
      select('Quarterworld', from: "new_operator")
      click_on 'Save'

      sleep 1

      expect(@location.reload.operator_id).to eq(o.id)
      expect(@location.phone).to eq(nil)
      expect(@location.website).to eq('http://www.pinballmap.com')
      expect(page).to have_content('Invalid phone format.')

      t = FactoryBot.create(:location_type, name: 'Bar')

      visit '/portland/?by_location_id=' + @location.id.to_s

      find('.meta_image').click
      fill_in("new_phone", with: '503-488-1938')
      fill_in("new_website", with: 'www.foo.test')
      select('Bar', from: "new_location_type")
      click_on 'Save'

      sleep 1

      expect(@location.reload.location_type_id).to eq(t.id)
      expect(@location.phone).to eq('503-488-1938')
      expect(@location.website).to eq('http://www.pinballmap.com')
      expect(page).to have_content('must begin with http:// or https://')
    end

    it 'does not save spam - website and phone' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      find('.meta_image').click
      fill_in("new_phone", with: 'THIS IS SPAM')
      click_on 'Save'

      sleep 1

      expect(@location.reload.phone).to eq(nil)

      visit '/portland/?by_location_id=' + @location.id.to_s

      find('.meta_image').click
      fill_in("new_phone", with: '')
      fill_in("new_website", with: 'THIS IS SPAM')
      click_on 'Save'

      sleep 1

      expect(@location.reload.website).to eq(nil)
    end

    it 'allows users to update a location metadata - stubbed out spam detection' do
      t = FactoryBot.create(:location_type, name: 'Bar')
      o = FactoryBot.create(:operator, region: @location.region, name: 'Quarterworld')

      visit '/portland/?by_location_id=' + @location.id.to_s

      find('.meta_image').click
      fill_in("new_website", with: 'http://www.foo.test')
      fill_in("new_phone", with: '503-285-3928')
      select('Bar', from: "new_location_type")
      select('Quarterworld', from: "new_operator")
      click_on 'Save'

      sleep 1

      expect(@location.reload.website).to eq('http://www.foo.test')
      expect(@location.phone).to eq('503-285-3928')
      expect(@location.operator_id).to eq(o.id)
      expect(@location.location_type_id).to eq(t.id)
      expect(@location.date_last_updated.strftime('%b %d, %Y')).to eq(Time.now.strftime('%b %d, %Y'))
      expect(@location.last_updated_by_user).to eq(@user)

      expect(page).to_not have_css('div#flash_error')
      expect(page).to have_content("Last updated by ssw on #{Time.now.strftime('%b %d, %Y')}")
    end

    it 'allows users to update all_ages and payment_type, and displays them' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      find('.meta_image').click
      select('Yes', from: "new_all_ages")
      select('Free Play', from: "new_payment_type")
      click_on 'Save'

      sleep 1

      expect(@location.reload.all_ages).to eq('Yes')
      expect(@location.payment_type).to eq('Free Play')

      expect(page).to have_content('All Ages')
      expect(page).to have_content('Free Play')
    end

    it 'shows a data management note when a Not option is selected, and does not display those values afterward' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      find('.meta_image').click

      expect(page).to_not have_css('.not_option_note', visible: true)

      select('Not All Ages', from: "new_all_ages")
      select('Not Free Play', from: "new_payment_type")

      expect(page).to have_css('.not_option_note', visible: true, count: 2)
      expect(page).to have_content('this selection is used for data management, but will not be displayed in the location details')

      click_on 'Save'

      sleep 1

      expect(@location.reload.all_ages).to eq('No')
      expect(@location.payment_type).to eq('No')

      expect(page).to_not have_content('All Ages')
      expect(page).to_not have_content('Free Play')
    end

    it 'allows users to update a location metadata - TWICE' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      find('.meta_image').click
      fill_in("new_website", with: 'http://www.foo.test')
      click_on 'Save'

      sleep 1

      expect(Location.find(@location.id).website).to eq('http://www.foo.test')
      expect(page).to_not have_css('div#flash_error')

      find('.meta_image').click
      fill_in("new_website", with: 'http://www.bar.test')
      click_on 'Save'

      sleep 1

      expect(Location.find(@location.id).website).to eq('http://www.bar.test')
      expect(page).to_not have_css('div#flash_error')
    end

    it 'does not allow descs with http://- stubbed out spam detection' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      find("#location_detail_location_#{@location.id} .meta_image").click
      fill_in("new_desc", with: 'http://hopethisdoesntwork.com foo bar baz')
      click_on 'Save'

      sleep 1

      expect(@location.reload.description).to eq(nil)
    end

    it 'does not allow descs with https://- stubbed out spam detection' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      find("#location_detail_location_#{@location.id} .meta_image").click
      fill_in("new_desc", with: 'https://hopethisdoesntwork.com foo bar baz')
      click_on 'Save'

      sleep 1

      expect(@location.reload.description).to eq(nil)
    end

    it 'allows users to update a location description - stubbed out spam detection' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      find("#location_detail_location_#{@location.id} .meta_image").click
      fill_in("new_desc", with: 'COOL DESC')
      click_on 'Save'

      sleep 1

      expect(Location.find(@location.id).description).to eq('COOL DESC')
      expect(Location.find(@location.id).date_last_updated.strftime('%b %d, %Y')).to eq(Time.now.strftime('%b %d, %Y'))
      expect(Location.find(@location.id).last_updated_by_user).to eq(@user)

      expect(page).to have_content("Last updated by ssw on #{Time.now.strftime('%b %d, %Y')}")
    end

    it 'allows users to update a location description - TWICE' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      find("#location_detail_location_#{@location.id} .meta_image").click
      fill_in("new_desc", with: 'COOL DESC')
      click_on 'Save'

      sleep 1

      expect(Location.find(@location.id).description).to eq('COOL DESC')

      find("#location_detail_location_#{@location.id} .meta_image").click
      fill_in("new_desc", with: 'COOLER DESC')
      click_on 'Save'

      sleep 1

      expect(Location.find(@location.id).description).to eq('COOLER DESC')
    end

    it 'allows users to update a location description - skips validation' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      find("#location_detail_location_#{@location.id} .meta_image").click
      fill_in("new_desc", with: 'COOL DESC')
      click_on 'Save'

      sleep 1

      expect(@location.reload.description).to eq('COOL DESC')
    end

    it 'does not error on nil descriptions' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      find("#location_detail_location_#{@location.id} .meta_image").click
      fill_in("new_desc", with: nil)
      click_on 'Save'

      sleep 1

      expect(@location.reload.description).to eq(nil)
    end

    it 'updates last updated' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      find("#location_detail_location_#{@location.id} .meta_image").click
      fill_in("new_desc", with: 'coooool')
      click_on 'Save'

      sleep 1

      expect(@location.reload.description).to eq('coooool')
      expect(@location.date_last_updated).to eq(Date.today)
    end

    it 'truncates descriptions to 550 characters' do
      visit '/portland/?by_location_id=' + @location.id.to_s

      string_that_is_too_large = <<HERE
Lorem ipsum dolor sit amet, consectetur adipiscing elit. Phasellus efficitur porta dui vel eleifend. Maecenas pulvinar varius euismod. Curabitur luctus diam quis pulvinar facilisis. Suspendisse eu felis sit amet eros cursus aliquam. Proin sit amet posuere. Lorem ipsum dolor sit amet, consectetur adipiscing elit. Phasellus efficitur porta dui vel eleifend. Maecenas pulvinar varius euismod. Curabitur luctus diam quis pulvinar facilisis. Suspendisse eu felis sit amet eros cursus aliquam. Proin sit amet posuere. Lorem ipsum dolor sit amet, consectetur adipiscing elit.
HERE

      find("#location_detail_location_#{@location.id} .meta_image").click
      fill_in("new_desc", with: string_that_is_too_large)
      click_on 'Save'

      sleep 1

      expect(@location.reload.description).to eq('Lorem ipsum dolor sit amet, consectetur adipiscing elit. Phasellus efficitur porta dui vel eleifend. Maecenas pulvinar varius euismod. Curabitur luctus diam quis pulvinar facilisis. Suspendisse eu felis sit amet eros cursus aliquam. Proin sit amet posuere. Lorem ipsum dolor sit amet, consectetur adipiscing elit. Phasellus efficitur porta dui vel eleifend. Maecenas pulvinar varius euismod. Curabitur luctus diam quis pulvinar facilisis. Suspendisse eu felis sit amet eros cursus aliquam. Proin sit amet posuere. Lorem ipsum dolor sit amet, consect')
    end
  end
end
