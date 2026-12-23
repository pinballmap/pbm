require 'spec_helper'

describe PagesController do
  before(:each) do
    @region = FactoryBot.create(:region, name: 'portland', full_name: 'Portland')
    @operator = FactoryBot.create(:operator, name: "Be Best Pinball", id: 47)
    @location = FactoryBot.create(:location, id: 41, region: @region, state: 'OR', name: "Clark's Depot", operator: @operator, city: "Vernon")
  end

  describe 'High roller list', type: :feature, js: true do
    it 'should have intro text that displays correct number of locations and machines for a region' do
      chicago_region = FactoryBot.create(:region, name: 'chicago')
      portland_location = FactoryBot.create(:location, region: @region)
      chicago_location = FactoryBot.create(:location, region: chicago_region)

      machine = FactoryBot.create(:machine)

      portland_lmx = FactoryBot.create(:location_machine_xref, location: @location, machine: machine)
      another_portland_lmx = FactoryBot.create(:location_machine_xref, location: portland_location, machine: machine)
      FactoryBot.create(:location_machine_xref, location: chicago_location, machine: machine)

      ssw_user = FactoryBot.create(:user, username: 'ssw')
      rtgt_user = FactoryBot.create(:user, username: 'rtgt')
      FactoryBot.create(:machine_score_xref, location_machine_xref: portland_lmx, score: 100, user: ssw_user)
      FactoryBot.create(:machine_score_xref, location_machine_xref: portland_lmx, score: 90, user: rtgt_user)
      FactoryBot.create(:machine_score_xref, location_machine_xref: another_portland_lmx, score: 200, user: ssw_user)

      visit '/portland/high_rollers'

      expect(page).to have_content('ssw: with 2 scores')
      expect(page).to have_content('rtgt: with 1 scores')
    end
  end

  describe 'Top 10 Machine Counts', type: :feature, js: true do
    it 'shows the top 10 machine counts on the about page' do
      11.times do |machine_name_counter|
        machine_name_counter.times do
          FactoryBot.create(:location_machine_xref, location: @location, machine: Machine.where(name: "Machine#{machine_name_counter}").first_or_create)
        end
      end

      visit '/portland/about'

      expect(page).to have_content(/#{10.downto(1).map { |n| "Machine#{n}\\s*#{n}" }.join('\s*')}/)
    end
  end

  describe 'Top 10 machines in a region', type: :feature do
    it 'combines machine group versions and only counts current machines in the region' do
      group = FactoryBot.create(:machine_group, name: 'Fallout')
      pro = FactoryBot.create(:machine, name: 'Fallout (Pro)', manufacturer: 'Stern', year: 2025, machine_group: group)
      le = FactoryBot.create(:machine, name: 'Fallout (LE)', manufacturer: 'Stern', year: 2025, machine_group: group)
      solo = FactoryBot.create(:machine, name: 'Eight Ball', manufacturer: 'Bally', year: 1977, machine_group: nil)
      elsewhere = FactoryBot.create(:location, region: FactoryBot.create(:region, name: 'chicago'))
      FactoryBot.create(:operator, name: 'Flip Co', region: @region)

      [ pro, pro, le, solo, solo ].each { |machine| FactoryBot.create(:location_machine_xref, location: @location, machine: machine) }
      FactoryBot.create(:location_machine_xref, location: elsewhere, machine: solo)
      FactoryBot.create(:location_machine_xref, location: @location, machine: solo).update_columns(deleted_at: Time.current)

      visit '/portland/about'

      expect(page).to have_link('Fallout', exact: true, href: "/portland/?by_machine_id=#{pro.id}")
      expect(page).to have_link('Eight Ball', exact: true, href: "/portland/?by_machine_id=#{solo.id}")
      expect(page).to have_content('Operators in Portland')
      expect(page).to have_content(/Top 10 Machines in Portland\s*Fallout\s*Stern, 2025\s*3\s*Eight Ball\s*Bally, 1977\s*2/)
      expect(page).not_to have_content('Fallout (')
    end

    it 'caches the list separately for each region' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      chicago = FactoryBot.create(:region, name: 'chicago', full_name: 'Chicago')
      FactoryBot.create(:location_machine_xref, location: @location, machine: FactoryBot.create(:machine, name: 'Cleo', machine_group: nil))
      FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location, region: chicago), machine: FactoryBot.create(:machine, name: 'Sassy', machine_group: nil))
      allow(Machine).to receive(:top_by_region).and_call_original

      2.times do
        visit '/portland/about'
        expect(page).to have_link('Cleo', exact: true)
        expect(page).not_to have_link('Sassy')
      end
      visit '/chicago/about'

      expect(page).to have_link('Sassy', exact: true)
      expect(page).not_to have_link('Cleo')
      expect(Machine).to have_received(:top_by_region).twice
    end
  end

  describe 'Stats top 25 machines', type: :feature do
    it 'combines machine group versions under the group name and counts ungrouped machines alone' do
      group = FactoryBot.create(:machine_group, name: 'Fallout')
      pro = FactoryBot.create(:machine, name: 'Fallout (Pro)', manufacturer: 'Stern', year: 2025, machine_group: group, lmx_count: 5)
      FactoryBot.create(:machine, name: 'Fallout (LE)', manufacturer: 'Stern', year: 2025, machine_group: group, lmx_count: 2)
      solo = FactoryBot.create(:machine, name: 'Eight Ball', manufacturer: 'Bally', year: 1977, machine_group: nil, lmx_count: 6)
      mm_group = FactoryBot.create(:machine_group, name: 'Medieval Madness')
      FactoryBot.create(:machine, name: 'Medieval Madness (Remake LE)', manufacturer: 'Chicago Gaming', year: 2016, machine_group: mm_group, lmx_count: 3)
      FactoryBot.create(:machine, name: 'Medieval Madness', manufacturer: 'Williams', year: 1997, machine_group: mm_group, lmx_count: 1)

      visit '/stats'

      expect(page).to have_link('Fallout', exact: true, href: "/map?by_machine_id=#{pro.id}")
      expect(page).to have_link('Eight Ball', exact: true, href: "/map?by_machine_id=#{solo.id}")
      expect(page).to have_link('Medieval Madness', exact: true)
      expect(page).not_to have_content('Fallout (Pro)')
      expect(page).to have_content(/Fallout\s*Stern, 2025\s*7\s*Eight Ball\s*Bally, 1977\s*6\s*Medieval Madness\s*Williams, 1997\s*4/)
    end
  end

  describe 'Stats location lists', type: :feature do
    it 'shows the biggest and most saved locations with their city, state and country' do
      big = FactoryBot.create(:location, name: 'Big Time Pinball', city: 'Portland', state: 'OR', machine_count: 345)
      saved = FactoryBot.create(:location, name: 'Chez Flipper', city: 'Paris', state: nil, country: 'FR', machine_count: 3)
      saved.update_columns(fave_count: 1234)

      visit '/stats'

      expect(page).to have_link('Big Time Pinball', href: "/map?by_location_id=#{big.id}", count: 1)
      expect(page).to have_link('Chez Flipper', href: "/map?by_location_id=#{saved.id}", count: 2)
      expect(page).to have_content(/25 biggest locations\s*Big Time Pinball\s*Portland, OR, United States\s*345/)
      expect(page).to have_content(/25 most saved locations\s*Chez Flipper\s*Paris, France\s*1,234/)
    end
  end

  describe 'Stats soft deletes', type: :feature do
    it 'leaves out removed machines and deleted edits' do
      machine = FactoryBot.create(:machine, name: 'Cleo')
      kept = FactoryBot.create(:location, name: 'Kept', city: 'Portland', state: 'OR')
      emptied = FactoryBot.create(:location, name: 'Emptied', city: 'Seattle', state: 'WA')
      FactoryBot.create(:location_machine_xref, location: kept, machine: machine)
      FactoryBot.create(:location_machine_xref, location: emptied, machine: machine).update_columns(deleted_at: Time.current)
      UserSubmission.delete_all
      FactoryBot.create(:user_submission)
      FactoryBot.create(:user_submission, deleted_at: Time.current)

      visit '/stats'

      expect(page).to have_content('1 maps edits')
      expect(page).to have_content(/Top 10 cities by number of machines\s*Portland, OR, United States\s*1\s*Top 25 users/)
    end
  end

  describe 'Stats caching', type: :feature do
    it 'serves the lists and charts from the cache instead of querying again' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      machine = FactoryBot.create(:machine, name: 'Cleo', year: Time.now.year)
      location = FactoryBot.create(:location, name: 'Big Time Pinball', machine_count: 345)
      FactoryBot.create(:location_machine_xref, location: location, machine: machine)
      FactoryBot.create(:user_submission, user: FactoryBot.create(:user), machine: machine, submission_type: UserSubmission::NEW_LMX_TYPE)

      visit '/stats'
      expect(page).to have_link('Big Time Pinball')

      queries = []
      count_queries = ->(*, payload) { queries << payload[:sql] if payload[:sql].match?(/GROUP BY|ORDER BY/) }
      ActiveSupport::Notifications.subscribed(count_queries, 'sql.active_record') { visit '/stats' }

      expect(page).to have_link('Big Time Pinball')
      expect(queries).to be_empty
    end
  end

  describe 'Links', type: :feature, js: true do
    it 'shows links in a region' do
      chicago = FactoryBot.create(:region, name: 'chicago', full_name: 'Chicago')

      FactoryBot.create(:region_link_xref, region: @region, description: 'foo')
      FactoryBot.create(:region_link_xref, region: chicago, name: 'chicago link 1', category: 'main links', sort_order: 2, description: 'desc1')
      FactoryBot.create(:region_link_xref, region: chicago, name: 'cool link 1', category: 'cool links', sort_order: 1, description: 'desc2')

      visit '/chicago/about'

      expect(page).to have_content("cool links\ncool link 1\ndesc2\nmain links\nchicago link 1\ndesc1")
    end

    it 'sort order does not cause headers to display twice' do
      FactoryBot.create(:region_link_xref, region: @region, description: 'desc', name: 'link 1', category: 'main links', sort_order: 2)
      FactoryBot.create(:region_link_xref, region: @region, description: 'desc', name: 'link 2', category: 'main links', sort_order: 1)
      FactoryBot.create(:region_link_xref, region: @region, description: 'desc', name: 'link 3', category: 'other category')

      visit "/#{@region.name}/about"

      expect(page).to have_content("main links\nlink 2\ndesc\nlink 1\ndesc\nother category\nlink 3\ndesc")
    end

    it 'makes a default link category called "Links"' do
      FactoryBot.create(:region_link_xref, region: @region, name: 'link 1', description: nil, category: nil)
      FactoryBot.create(:region_link_xref, region: @region, name: 'link 2', description: nil, category: '')
      FactoryBot.create(:region_link_xref, region: @region, name: 'link 3', description: nil, category: ' ')
      FactoryBot.create(:region_link_xref, region: @region, name: 'link 4', description: nil, category: 'other category')

      visit "/#{@region.name}/about"

      expect(page).to have_content("Links\nlink 1\nlink 2\nlink 3\nother category\nlink 4")
    end

    it 'Mixing sort_order and nil sort_order links does not error' do
      FactoryBot.create(:region_link_xref, region: @region, name: 'Minnesota Pinball - The "Pin Cities"', url: 'https://somesite.site', description: 'Your best source for everything pinball in Minnesota!  Events, leagues, locations, games and more!', category: 'Pinball Map Links', sort_order: 1)
      FactoryBot.create(:region_link_xref, region: @region, name: 'Pinball Map Store', url: 'http://blog.pinballmap.com', description: 'News, questions, feelings.', category: 'Pinball Map Links', sort_order: nil)

      visit "/#{@region.name}/about"

      expect(page).to have_content("Links\nPinball Map Store\nNews, questions, feelings.\nMinnesota Pinball - The \"Pin Cities\"\nYour best source for everything pinball in Minnesota! Events, leagues, locations, games and more!")
    end
  end

  describe 'Location suggestions', type: :feature, js: true do
    it 'limits state dropdown to unique states within a region' do
      @user = FactoryBot.create(:user, username: 'ssw', email: 'ssw@yeah.test', created_at: '02/02/2016')
      login(@user)
      chicago = FactoryBot.create(:region, name: 'chicago')

      FactoryBot.create(:location, region: @region, state: 'WA')
      FactoryBot.create(:location, region: chicago, state: 'IL')
      login

      visit "/#{@region.name}/suggest"
      expect(page).to have_select('location_state', options: [ '', 'OR', 'WA' ])
    end

    it 'does not show form if not logged in' do
      visit "/#{@region.name}/suggest"
      expect(page).to have_content('To suggest a new location you first need to login. Thank you!')
    end

    describe 'place autocomplete' do
      def stub_places(names)
        execute_script(<<~JS, names)
          const names = arguments[0];
          window.google = { maps: { places: {
            AutocompleteSessionToken: class {},
            AutocompleteSuggestion: {
              fetchAutocompleteSuggestions: async (request) => {
                window.placesRequest = request;
                return { suggestions: names.map(name => ({ placePrediction: { mainText: { text: name } } })) };
              }
            }
          } } };
          initPlaceAutocomplete();
        JS
      end

      it "is started by Google's script, which loads after the function it calls" do
        login
        visit '/suggest'

        started = evaluate_script(<<~JS)
          (() => {
            const google = document.querySelector('script[src*="maps.googleapis.com/maps/api/js?"]');
            const callback = google && new URL(google.src).searchParams.get('callback');
            const ours = callback && [...document.scripts].find(s => s.text.includes(`function ${callback}(`));
            return !!ours && !!(ours.compareDocumentPosition(google) & Node.DOCUMENT_POSITION_FOLLOWING);
          })()
        JS
        expect(started).to be(true)
      end

      it 'biases results toward the region and shows a hint under them' do
        @region.update!(lat: 45.5, lon: -122.6)
        login
        visit "/#{@region.name}/suggest"
        stub_places([ "Trader Joe's" ])
        fill_in 'location_name', with: 'Trader'

        expect(page).to have_css('#place_suggestions li', count: 2)
        expect(page).to have_css('#place_suggestions li[role=option]', text: "Trader Joe's")
        expect(page).to have_css('#place_suggestions li:last-child', text: "Don't see it?")
        expect(evaluate_script('window.placesRequest.locationBias')).to eq('center' => { 'lat' => 45.5, 'lng' => -122.6 }, 'radius' => 50_000)
      end

      it 'leaves the bias to Google without a region, and shows the hint when nothing matches' do
        login
        visit '/suggest'
        stub_places([])
        fill_in 'location_name', with: 'Nowhere'

        expect(page).to have_css('#place_suggestions li', count: 1, text: "Don't see it?")
        expect(evaluate_script("'locationBias' in window.placesRequest")).to be(false)
      end
    end

    describe 'picking a place' do
      def pick_place(address, components)
        execute_script(<<~JS, address, components)
          const [formattedAddress, components] = arguments;
          const place = {
            id: 'picked', displayName: 'Arcade', formattedAddress,
            addressComponents: Object.entries(components).map(([type, text]) => ({ types: [type], longText: text, shortText: text })),
            fetchFields: async () => {}
          };
          window.google = { maps: { places: {
            AutocompleteSessionToken: class {},
            AutocompleteSuggestion: {
              fetchAutocompleteSuggestions: async () => ({ suggestions: [{ placePrediction: { mainText: { text: 'Arcade' }, toPlace: () => place } }] })
            }
          } } };
          window.fetch = () => new Promise(() => {});
          document.getElementById('submit_location').addEventListener('submit', (e) => e.preventDefault());
          initPlaceAutocomplete();
        JS
        fill_in 'location_name', with: 'Arc'
        find('#place_suggestions li[role=option]').click
        expect(page).to have_field('location_name', with: 'Arcade')
        expect(page).to have_field('location_country', with: components['country'])
      end

      def submitted_place_id(number:, street:, edits:)
        pick_place("#{street}, New York, NY 10001, USA", { 'locality' => 'New York', 'postal_code' => '10001', 'administrative_area_level_1' => 'NY', 'country' => 'US', 'street_number' => number }.compact)
        edits.each { |field, value| fill_in field, with: value }
        execute_script("document.getElementById('submit_location').dispatchEvent(new Event('submit', { cancelable: true }))")
        find('#place_id', visible: false).value
      end

      before(:each) do
        login
        visit '/suggest'
      end

      it 'fills in the street number and city for addresses in different formats' do
        [
          [ 'Via Torino, 40, 20123 Milano MI, Italy', { 'street_number' => '40', 'locality' => 'Milano', 'administrative_area_level_2' => 'Città metropolitana di Milano', 'postal_code' => '20123', 'country' => 'IT' }, 'Via Torino, 40', 'Milano', '20123' ],
          [ '388 Union Ave, Brooklyn, NY 11211, USA', { 'street_number' => '388', 'sublocality_level_1' => 'Brooklyn', 'administrative_area_level_2' => 'Kings County', 'postal_code' => '11211', 'country' => 'US' }, '388 Union Ave', 'Brooklyn', '11211' ],
          [ 'Av. Paulista, 1000 - Bela Vista, São Paulo - SP, Brazil', { 'street_number' => '1000', 'sublocality_level_1' => 'Bela Vista', 'administrative_area_level_2' => 'São Paulo', 'country' => 'BR' }, 'Av. Paulista, 1000 - Bela Vista', 'São Paulo', '' ],
          [ '100 Nathan Rd, Tsim Sha Tsui, Kowloon, Hong Kong', { 'street_number' => '100', 'administrative_area_level_1' => 'Kowloon', 'country' => 'HK' }, '100 Nathan Rd', 'Kowloon', '' ],
          [ 'Main St, USA', { 'country' => 'US' }, 'Main St', '', '' ]
        ].each do |address, components, street, city, zip|
          pick_place(address, components)
          expect(%w[street city zip].map { |field| find("#location_#{field}").value }).to eq([ street, city, zip ])
          expect(find('#location_state').value).to eq(components['country'] == 'HK' ? '' : components['administrative_area_level_1'].to_s)
        end
      end

      it 'keeps the place_id for corrections' do
        [
          { 'location_name' => 'Better Arcade' },
          { 'location_street' => '123 5th Avenue, Suite 9' },
          { 'location_street' => '123 Fifth Ave' },
          { 'location_city' => 'Brooklyn' }
        ].each do |edits|
          expect(submitted_place_id(number: '123', street: '123 5th Ave', edits: edits)).to eq('picked'), edits.to_s
        end
        expect(submitted_place_id(number: nil, street: 'Pier Rd', edits: { 'location_street' => 'Pier Road' })).to eq('picked')
      end

      it 'clears the place_id when the street number changes, or without a number, both street and city' do
        expect(submitted_place_id(number: '123', street: '123 5th Ave', edits: { 'location_street' => '4500 Oak Ave' })).to eq('')
        expect(submitted_place_id(number: nil, street: 'Pier Rd', edits: { 'location_street' => 'Oak Ave', 'location_city' => 'Albany' })).to eq('')
      end
    end

    it 'prompts user to confirm when place_id already exists' do
      FactoryBot.create(:location, name: 'Jeff Time', place_id: 'tgtgtgtgtgtgtg')
      FactoryBot.create(:machine, name: 'Pirates of the Caribbean', manufacturer: 'Gem', year: 1991)
      login

      visit "/suggest"

      fill_in "location_name", with: "Jeff Time"
      fill_in "location_street", with: "123 Eye Way"
      execute_script('document.getElementById("place_id").value = "tgtgtgtgtgtgtg";')

      first('.select2-container', minimum: 1).click
      find('.select2-results__option--highlighted', text: 'Pirates of the Caribbean').click

      click_button "Submit New Location"

      alert = nil
      until alert
        alert = page.driver.browser.switch_to.alert rescue nil
        sleep(0.1)
      end

      text = alert.text

      expect(text).to eq("This location seems to already be on the map. Did you search first? Are you sure you want to submit it?")
    end
  end

  describe 'Homepage', type: :feature, js: true do
    it 'shows the proper page title' do
      visit '/'

      expect(page).to have_title('Pinball Map')
      expect(page).not_to have_title('App')
    end
  end

  describe 'Pages', type: :feature, js: true do
    it 'show the proper page title' do
      FactoryBot.create(:user, id: 111)
      visit '/app'
      expect(page).to have_title('App')

      visit '/donate'
      expect(page).to have_title('Donate')

      visit '/store'
      expect(page).to have_title('Store')

      visit '/addscore'
      expect(page).to have_title('Add High Score')

      visit '/faq'
      expect(page).to have_title('FAQ')

      visit '/stats'
      expect(page).to have_title('Stats')

      visit '/users/111/profile'
      expect(page).to have_title('User Profile')

      visit "/#{@region.name}/about"
      expect(page).to have_title('About')

      visit "/#{@region.name}/suggest"
      expect(page).to have_title('Suggest')

      visit "/#{@region.name}/events"
      expect(page).to have_title('Events')

      visit "/#{@region.name}/high_rollers"
      expect(page).to have_title('High Scores')

      visit '/map/?by_location_id=1234'
      expect(page).to have_title('Pinball Map')

      visit "/map/?by_location_id=#{@location.id}"
      expect(page).to have_title("Clark's Depot")
    end
  end

  describe 'Landing page for a region', type: :feature, js: true do
    it 'shows the proper location and machine counts in the intro text' do
      chicago = FactoryBot.create(:region, name: 'chicago')
      machine = FactoryBot.create(:machine)

      FactoryBot.create(:location_machine_xref, location: @location, machine: machine)
      FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location, region: @region), machine: machine)

      FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location, region: chicago), machine: machine)

      visit '/portland'

      expect(page).to have_content('2 locations & 2 machines')
    end

    it 'shows the proper page title' do
      visit '/portland'

      expect(page).to have_title('Portland Pinball Map')
      expect(page).not_to have_title('Apps')
    end
  end

  describe 'admin', type: :feature, js: true do
    it 'presents a link to the admin pages if you are an admin' do
      visit '/'
      find('#menu_button').click

      expect(page).to_not have_content('Admin')
      expect(page).to have_content('Login')

      visit '/portland'
      find('#menu_button').click

      expect(page).to_not have_content('Admin')
      expect(page).to have_content('Login')

      user = FactoryBot.create(:user)
      login(user)

      visit '/'
      find('#menu_button').click

      expect(page).to_not have_content('Admin')
      expect(page).to have_content('Logout')

      visit '/portland'
      find('#menu_button').click

      expect(page).to_not have_content('Admin')
      expect(page).to have_content('Logout')

      user = FactoryBot.create(:user, region_id: @region.id)
      login(user)

      visit '/'
      find('#menu_button').click

      expect(page).to have_content('Admin')
      expect(page).to have_content('Logout')

      visit '/portland'
      find('#menu_button').click

      expect(page).to have_content('Admin')
      expect(page).to have_content('Logout')
    end
  end

  describe 'get_a_profile', type: :feature, js: true do
    it 'redirects you to your user profile page if you are logged in' do
      visit '/inspire_profile'

      expect(page).to have_current_path(inspire_profile_path)

      user = FactoryBot.create(:user, id: 10)
      login(user)

      visit '/inspire_profile'

      expect(page).to have_current_path(profile_user_path(user.id))
    end
  end

  describe 'activity page and filtering', type: :feature, js: true do
    before(:each) do
      @user2 = FactoryBot.create(:user, username: 'pbm', id: 11, admin_title: "Administrator", contributor_rank: "Super Mapper", operator: @operator)
      @user3 = FactoryBot.create(:user, username: 'ssw', id: 12, admin_title: "Administrator", contributor_rank: "Super Mapper", operator: @operator)
      @other_region_location = FactoryBot.create(:location, city: 'Hillsboro', zip: '97005', name: "Ripley's Hut", region: @other_region, operator: @operator)
      @other_region = FactoryBot.create(:region, name: 'seattle', full_name: 'Seattle')

      FactoryBot.create(:user_submission, created_at: '2025-01-02', region: @region, region_id: @region.id, location: @location, location_name: @location.name, city_name: @location.city, user: @user2, user_name: 'pbm', high_score: '5555', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_SCORE_TYPE, submission: "pbm added a high score of 5,555 on Sassy Madness at Clark's Depot in Vernon")

      FactoryBot.create(:user_submission, created_at: '2025-01-02', region: @region, region_id: @region.id, location: @location, location_name: @location.name, city_name: @location.city, user: @user3, user_name: 'ssw', high_score: '9000', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_SCORE_TYPE, submission: "ssw added a high score 9,000 on Sassy Madness at Clark's Depot in Vernon")

      FactoryBot.create(:user_submission, created_at: '2025-01-02', region: @region, region_id: @region.id, location: @location, location_name: @location.name, city_name: @location.city, user_name: 'ssw', submission_type: UserSubmission::ADD_LOCATION_TYPE, submission: "New location added: Clark's Depot in Vernon by ssw")

      FactoryBot.create(:user_submission, created_at: '2025-01-02', region: @region, region_id: @region.id, location: @location, location_name: @location.name, user_name: 'ssw', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_LMX_TYPE, submission: "Sassy Madness added to Clark's Depot by ssw")

      FactoryBot.create(:user_submission, created_at: '2025-01-02', region: @region, region_id: @region.id, location: @location, location_name: @location.name, user_name: 'ssw', machine_name: 'Sassy Madness', submission_type: UserSubmission::REMOVE_MACHINE_TYPE, submission: "Sassy Madness removed from Clark's Depot by ssw")

      FactoryBot.create(:user_submission, created_at: '2025-01-02', region: @other_region, region_id: @other_region.id, location: @location, location_name: @location.name, user: @user2, user_name: 'pbm', machine_name: 'Sassy Madness', submission_type: UserSubmission::REMOVE_MACHINE_TYPE, submission: "Sassy Madness removed from Clark's Depot by pbm")

      FactoryBot.create(:user_submission, created_at: '2025-01-03', region: @other_region, region_id: @other_region.id, location: @other_region_location, location_name: @other_region_location.name, user_name: 'ssw', machine_name: 'Pizza Attack', submission_type: UserSubmission::REMOVE_MACHINE_TYPE, submission: "Pizza Attack removed from Ripley's Hut by ssw")

      FactoryBot.create(:user_submission, created_at: '2025-01-03', region: @other_region, region_id: @other_region.id, location: @other_region_location, location_name: @other_region_location.name, user_name: 'ssw', machine_name: 'Pizza Attack', submission_type: UserSubmission::NEW_LMX_TYPE, submission: "Pizza Attack added to Ripley's Hut by ssw")

      FactoryBot.create(:user_submission, created_at: '2025-01-04', region: @region, region_id: @region.id, location_name: 'Doughnut Haven', user_name: 'ssw', machine_name: 'Pizza Attack', submission_type: UserSubmission::NEW_LMX_TYPE, deleted_at: '2025-01-04', submission: "Pizza Attack added to Doughnut Haven by ssw")

      FactoryBot.create(:user_submission, created_at: '2025-01-04', region: @region, region_id: @region.id, location_name: 'Crappys Bar', user_name: 'ssw', machine_name: 'Bongo Premium', submission_type: UserSubmission::NEW_LMX_TYPE, deleted_at: '2025-01-04')
    end
    it 'shows region activity' do
      visit '/portland/activity'

      expect(page).to have_content("Here's a feed of edits to the Portland Pinball Map")
      expect(page).to have_content("New location added: Clark's Depot in Vernon")
      expect(page).to have_content("added to Clark's Depot")
      expect(page).to have_content("removed from Clark's Depot")
      expect(page).to_not have_content("added to Ripley's Hut")
      expect(page).to_not have_content("removed from Ripley's Hut")
      expect(page).to_not have_content("Crappys Bar")
      expect(page).to have_link("Clark's Depot")
      expect(page).to_not have_content("added to Doughnut Haven")
      expect(page).to_not have_selector('.user_admin_container')
      expect(page).to_not have_selector('.user_operator_container')
      expect(page).to_not have_selector('.rank_icon_SuperMapper')
    end
    it 'excludes high scores if logged out' do
      visit '/portland/activity'

      expect(page).to_not have_content("9,000")
      expect(page).to_not have_content("5,555")
    end
    it 'includes only high scores from logged in user' do
      login(@user2)
      visit '/portland/activity'

      expect(page).to have_content("5,555")
      expect(page).to_not have_content("9,000")
    end
    it 'filters region activity' do
      visit '/portland/activity'

      find('#page_activity_filter_modal_button').click
      find('label.activity_filter_btn', text: 'Machine added').click
      find('.apply_filters_button').click

      expect(page).to have_content("Here's a feed of edits to the Portland Pinball Map")
      expect(page).to have_content("added to Clark's Depot")
      expect(page).to_not have_content("added to Ripley's Hut")
      expect(page).to_not have_content("removed from Ripley's Hut")
      expect(page).to_not have_content("removed from Clark's Depot")
      expect(page).to_not have_content("added to Doughnut Haven")
    end
    it 'shows global activity' do
      visit '/activity'

      expect(page).to have_content('Recent Activity')
      expect(page).to have_content("added to Clark's Depot")
      expect(page).to have_content("removed from Clark's Depot")
      expect(page).to have_content("added to Ripley's Hut")
      expect(page).to have_content("removed from Ripley's Hut")
      expect(page).to_not have_content("added to Doughnut Haven")
      expect(page).to have_selector('.user_admin_container', visible: :visible)
      expect(page).to have_selector('.user_operator_container', visible: :visible)
      expect(page).to have_selector('.rank_icon_SuperMapper', visible: :visible)
    end
    it 'excludes high scores if logged out' do
      visit '/activity'

      expect(page).to_not have_content("9,000")
      expect(page).to_not have_content("5,555")
    end
    it 'includes only high scores from logged in user' do
      login(@user2)
      visit '/activity'

      expect(page).to have_content("5,555")
      expect(page).to_not have_content("9,000")
    end
    it 'filters activity' do
      visit '/activity'

      find('#page_activity_filter_modal_button').click
      find('label.activity_filter_btn', text: 'Machine added').click
      find('.apply_filters_button').click

      expect(page).to have_content("added to Clark's Depot")
      expect(page).to have_content("added to Ripley's Hut")
      expect(page).to_not have_content("removed from Ripley's Hut")
      expect(page).to_not have_content("removed from Clark's Depot")
      expect(page).to_not have_content("added to Doughnut Haven")

      find('#page_activity_filter_modal_button').click
      find('label.activity_filter_btn', text: 'Machine added').click
      find('.apply_filters_button').click

      expect(page).to have_content("added to Clark's Depot")
      expect(page).to have_content("added to Ripley's Hut")
      expect(page).to have_content("removed from Ripley's Hut")
      expect(page).to have_content("removed from Clark's Depot")
      expect(page).to_not have_content("added to Doughnut Haven")
    end
    it 'filters activity to all scores' do
      login(@user2)
      visit '/activity'

      find('#page_activity_filter_modal_button').click
      find('label.activity_filter_btn', text: 'All scores').click
      find('.apply_filters_button').click

      expect(page).to have_content("5,555")
      expect(page).to have_content("9,000")
      expect(page).to_not have_content("added to Clark's Depot")
      expect(page).to_not have_content("removed from Clark's Depot")
    end
    it 'shows all scores when logged out' do
      visit '/activity'

      find('#page_activity_filter_modal_button').click
      find('label.activity_filter_btn', text: 'All scores').click
      find('.apply_filters_button').click

      expect(page).to have_content("5,555")
      expect(page).to have_content("9,000")
    end
  end

  describe 'activity page pagination', type: :feature, js: true do
    before(:each) do
      @other_region_location = FactoryBot.create(:location, city: 'Hillsboro', zip: '97005', name: "Ripley's Hut", region: @other_region)
      @other_region = FactoryBot.create(:region, name: 'seattle', full_name: 'Seattle')
      20.times do
        FactoryBot.create(:user_submission, created_at: '2025-01-01', region: @region, region_id: @region.id, location: @location, location_name: @location.name, user_name: 'ssw', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_LMX_TYPE, submission: "Sassy Madness added to Clark's Depot by ssw")

        FactoryBot.create(:user_submission, created_at: '2025-01-01', region: @other_region, region_id: @other_region.id, location: @other_region_location, location_name: @other_region_location.name, user_name: 'ssw', machine_name: 'Pizza Attack', submission_type: UserSubmission::NEW_LMX_TYPE, submission: "Sassy Madness added to Ripley's Hut by ssw")

        FactoryBot.create(:user_submission, created_at: '2025-01-02', region: @region, region_id: @region.id, location: @location, location_name: @location.name, user_name: 'ssw', machine_name: 'Sassy Madness', submission_type: UserSubmission::REMOVE_MACHINE_TYPE, submission: "Sassy Madness removed from Clark's Depot by ssw")

        FactoryBot.create(:user_submission, created_at: '2025-01-02', region: @other_region, region_id: @other_region.id, location: @other_region_location, location_name: @other_region_location.name, user_name: 'ssw', machine_name: 'Pizza Attack', submission_type: UserSubmission::REMOVE_MACHINE_TYPE, submission: "Pizza Attack removed from Ripley's Hut by ssw")

        FactoryBot.create(:user_submission, created_at: '2025-01-03', region: @region, region_id: @region.id, location: @location, location_name: @location.name, user_name: 'ssw', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_CONDITION_TYPE, comment: 'hello there', submission: 'hello there')

        FactoryBot.create(:user_submission, created_at: '2025-01-03', region: @other_region, region_id: @other_region.id, location: @other_region_location, location_name: @other_region_location.name, user_name: 'ssw', machine_name: 'Pizza Attack', submission_type: UserSubmission::NEW_CONDITION_TYPE, comment: 'bye', submission: 'bye')
      end
    end
    it 'shows region pagination and respects regional results' do
      visit '/portland/activity'

      expect(page).to have_link("2")
      expect(page).to_not have_content("Pizza Attack")
    end
    it 'respects regional results on next page' do
      visit '/portland/activity'

      click_link("2")

      expect(page).to_not have_content("Pizza Attack")
    end
    it 'shows page 2 content on page 2' do
      visit '/activity'

      click_link("2")

      expect(page).to have_content("added to Clark's Depot")
      expect(page).to have_content("added to Ripley's Hut")
      expect(page).to_not have_content("bye")
      expect(page).to_not have_content("hello there")
    end
    it 'respects filter on next page' do
      20.times do
        FactoryBot.create(:user_submission, created_at: '2025-01-03', region: @region, region_id: @region.id, location: @location, location_name: @location.name, user_name: 'ssw', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_LMX_TYPE, submission: "Sassy Madness added to Ripley's Hut by ssw")

        FactoryBot.create(:user_submission, created_at: '2024-12-31', region: @region, region_id: @region.id, location: @location, location_name: @location.name, user_name: 'ssw', machine_name: 'Congo', submission_type: UserSubmission::NEW_LMX_TYPE, submission: "Congo added to Ripley's Hut by ssw")
      end
      visit '/activity'

      find('#page_activity_filter_modal_button').click
      find('label.activity_filter_btn', text: 'Machine added').click
      find('.apply_filters_button').click
      click_link("2")

      expect(page).to_not have_content("removed from")
      expect(page).to have_content("Congo")
      expect(page).to have_content("added to Ripley's Hut")
      expect(page).to_not have_content("bye")
      expect(page).to_not have_content("hello there")
    end
  end

  describe 'Photos', type: :feature do
    it 'redirects non-admins away' do
      login(FactoryBot.create(:user))

      visit '/photos'

      expect(page).to have_current_path(root_path)
    end

    it 'lists photos with location links for admins' do
      login(FactoryBot.create(:user, region: @region))
      lpx = FactoryBot.create(:location_picture_xref, location: @location)

      visit '/photos'

      expect(page).to have_css(".location_picture_xref_#{lpx.id} img")
      expect(page).to have_link("Clark's Depot", href: "/map?by_location_id=#{@location.id}")
    end

    it 'opens photos in the lightbox', js: true do
      login(FactoryBot.create(:user, region: @region))
      FactoryBot.create(:location_picture_xref, location: @location)

      visit '/photos'
      find('a.photo_review_thumb').click

      expect(page).to have_css('#lightbox', visible: true)
      expect(page).to have_button('Remove this photo')
    end

    it 'shows uploaders without an admin link to regular admins' do
      uploader = FactoryBot.create(:user, username: 'uploader')
      FactoryBot.create(:location_picture_xref, location: @location, user: uploader)

      login(FactoryBot.create(:user, region: @region))
      visit '/photos'

      expect(page).to have_content('uploader')
      expect(page).to_not have_link('uploader')
    end

    it 'links uploaders to the admin user page for super admins' do
      uploader = FactoryBot.create(:user, username: 'uploader')
      FactoryBot.create(:location_picture_xref, location: @location, user: uploader)

      login(FactoryBot.create(:user, region: @region, is_super_admin: true))
      visit '/photos'

      expect(page).to have_link('uploader', href: "/admin/user/#{uploader.id}")
    end

    it 'only shows photos from the region on the regional page' do
      other_location = FactoryBot.create(:location, region: FactoryBot.create(:region, name: 'chicago'))
      portland_lpx = FactoryBot.create(:location_picture_xref, location: @location)
      chicago_lpx = FactoryBot.create(:location_picture_xref, location: other_location)

      login(FactoryBot.create(:user, region: FactoryBot.create(:region, name: 'seattle')))
      visit '/portland/photos'

      expect(page).to have_css(".location_picture_xref_#{portland_lpx.id}")
      expect(page).to_not have_css(".location_picture_xref_#{chicago_lpx.id}")

      visit '/photos'

      expect(page).to have_css(".location_picture_xref_#{portland_lpx.id}")
      expect(page).to have_css(".location_picture_xref_#{chicago_lpx.id}")
    end

    it 'paginates at 10 photos per page' do
      login(FactoryBot.create(:user, region: @region))
      11.times { FactoryBot.create(:location_picture_xref, location: @location) }

      visit '/photos'

      expect(page).to have_css('.photo_review_item', count: 10)
      expect(page).to have_css('#photos_pagination')
    end
  end
end
