require 'spec_helper'

describe MapsController do
  before(:each) do
    @region = FactoryBot.create(:region, name: 'portland', full_name: 'Portland')
    @location = FactoryBot.create(:location, region: @region, state: 'OR')
  end

  describe 'not_in_life_list', type: :request do
    it "never applies another user's life list" do
      machine = FactoryBot.create(:machine)
      FactoryBot.create(:location_machine_xref, location: @location, machine: machine)
      other_user = FactoryBot.create(:user_machine_xref, machine: machine).user

      [ map_location_data_path, locations_path ].each do |path|
        get path, params: { by_location_id: @location.id, not_in_life_list: other_user.id }

        expect(response.body).to include(@location.name)
      end
    end
  end

  describe 'map_location_data', type: :request do
    it 'excludes a name-matched location when it does not satisfy an active machine filter' do
      matching_machine = FactoryBot.create(:machine, name: 'Transformers')
      FactoryBot.create(:location_machine_xref, location: @location, machine: matching_machine)
      other_machine = FactoryBot.create(:machine, name: 'Pokemon')

      get map_location_data_path, params: { address: @location.name, by_machine_single_id: [ other_machine.id ] }

      expect(response.body).not_to include(@location.name)
      expect(response.body).to include("locations_geojson = JSON.parse('[]')")
    end

    it 'includes a name-matched location when it satisfies an active machine filter' do
      matching_machine = FactoryBot.create(:machine, name: 'Transformers')
      FactoryBot.create(:location_machine_xref, location: @location, machine: matching_machine)

      get map_location_data_path, params: { address: @location.name, by_machine_single_id: [ matching_machine.id ] }

      expect(response.body).to include(@location.name)
    end
  end

  describe 'get_bounds', type: :request do
    let(:bounds_data) { { sw: { lat: -90, lng: -180 }, ne: { lat: 90, lng: 180 } } }

    before(:each) do
      # a second location within bounds forces the multi-result list branch
      # (a single result renders the location detail partial instead, which has no distance div)
      FactoryBot.create(:location, name: 'Second Location', region: @region, state: 'OR', lat: '12.12', lon: '-12.12')
    end

    def json
      JSON.parse(response.body)
    end

    def list_html
      json['html']
    end

    it 'returns markers and the list by default' do
      post get_bounds_path, params: { boundsData: bounds_data }

      expect(json['features'].map { |f| f['id'] }).to contain_exactly(@location.id, Location.find_by(name: 'Second Location').id)
      expect(list_html).to include('2 locations')
      expect(list_html).to include('Second Location')
      # Viewport results never reposition the map or touch the URL
      expect(list_html).not_to include('showLocations')
      expect(list_html).not_to include('pushState')
    end

    it 'skips the markers when markers=0, still counting the locations in the list' do
      post get_bounds_path, params: { boundsData: bounds_data, markers: '0' }

      expect(json).not_to have_key('features')
      expect(list_html).to include('2 locations')
    end

    it 'skips the list when list=0' do
      post get_bounds_path, params: { boundsData: bounds_data, list: '0' }

      expect(json).not_to have_key('html')
      expect(json['features'].size).to eq(2)
    end

    it 'says so when nothing is in view' do
      post get_bounds_path, params: { boundsData: { sw: { lat: 1, lng: 1 }, ne: { lat: 2, lng: 2 } } }

      expect(json['features']).to eq([])
      expect(list_html).to include('No results in the current map view.')
    end

    it 'shows distance from nearby_lat/nearby_lon when present (Nearby locations search)' do
      post get_bounds_path, params: { boundsData: bounds_data, nearby_lat: '11.11', nearby_lon: '-11.11' }

      expect(list_html).to include('alt="distance"')
    end

    context 'with sort=near' do
      # centered on (12, -12): Second Location is nearer the center, Zebra Bar nearer the user
      let(:city_bounds) { { sw: { lat: 10, lng: -14 }, ne: { lat: 14, lng: -10 } } }

      before(:each) do
        FactoryBot.create(:location, name: 'Zebra Bar', region: @region, state: 'OR', lat: '11.11', lon: '-11.11')
      end

      it 'sorts by distance from a device position on the map, with no note' do
        post get_bounds_path, params: { boundsData: city_bounds, sort: 'near', nearby_lat: '11.1', nearby_lon: '-11.1', nearby_source: 'device' }
        expect(list_html.index('Zebra Bar')).to be < list_html.index('Second Location')
        expect(list_html).to include('<span>Near</span>')
        expect(list_html).to include('data-near="1"')
        expect(list_html).to include('alt="distance"')
        expect(list_html).not_to include('sort_note')
      end

      it 'sorts by an IP position on the map, hiding distances and noting it is approximate' do
        post get_bounds_path, params: { boundsData: city_bounds, sort: 'near', nearby_lat: '11.1', nearby_lon: '-11.1', nearby_source: 'ip' }
        expect(list_html.index('Zebra Bar')).to be < list_html.index('Second Location')
        expect(list_html).not_to include('alt="distance"')
        expect(list_html).to include('Sorted by your approximate location.')
        expect(list_html).to include('findClosestLocations()')
      end

      it 'sorts from the map center when the user position is off the map' do
        post get_bounds_path, params: { boundsData: city_bounds, sort: 'near', nearby_lat: '45.5', nearby_lon: '-122.6', nearby_source: 'device' }
        expect(list_html.index('Second Location')).to be < list_html.index('Zebra Bar')
        expect(list_html).to include('<span>Near</span>')
        expect(list_html).to include('Sorted by distance from the center of the map.')
        expect(list_html).not_to include('alt="distance"')

        post get_bounds_path, params: { boundsData: city_bounds, sort: 'name', nearby_lat: '45.5', nearby_lon: '-122.6', nearby_source: 'device' }
        expect(list_html).to include('alt="distance"')
      end

      it 'sorts from the map center when there is no user position' do
        post get_bounds_path, params: { boundsData: city_bounds, sort: 'near' }
        expect(list_html.index('Second Location')).to be < list_html.index('Zebra Bar')
        expect(list_html).to include('<span>Near</span>')
        expect(list_html).to include('data-near="1"')
        expect(list_html).to include('Sorted by distance from the center of the map.')
      end

      it 'handles bounds that cross the antimeridian' do
        FactoryBot.create(:location, name: 'Fiji Bar', region: @region, state: 'OR', lat: '-17.7', lon: '178.0')
        FactoryBot.create(:location, name: 'Samoa Bar', region: @region, state: 'OR', lat: '-13.8', lon: '-171.8')
        pacific = { sw: { lat: -25, lng: 170 }, ne: { lat: -5, lng: -165 } }

        post get_bounds_path, params: { boundsData: pacific, sort: 'near', nearby_lat: '-13.8', nearby_lon: '-171.7', nearby_source: 'device' }
        expect(list_html.index('Samoa Bar')).to be < list_html.index('Fiji Bar')

        post get_bounds_path, params: { boundsData: pacific, sort: 'near', nearby_lat: '-17.7', nearby_lon: '178.1', nearby_source: 'device' }
        expect(list_html.index('Fiji Bar')).to be < list_html.index('Samoa Bar')
      end
    end

    it 'does not show distance when nearby_lat/nearby_lon are absent (plain bounds search)' do
      post get_bounds_path, params: { boundsData: bounds_data }

      expect(list_html).not_to include('alt="distance"')
    end

    it 'filters by by_opdb_id, which has no machine-picker widget of its own and would otherwise be dropped on a pan-and-refresh' do
      matching_machine = FactoryBot.create(:machine, name: 'Transformers', machine_group: nil, opdb_id: 'abc123')
      FactoryBot.create(:location_machine_xref, location: @location, machine: matching_machine)

      post get_bounds_path, params: { boundsData: bounds_data, by_opdb_id: [ 'abc123' ] }

      expect(list_html).to include(@location.name)
      expect(list_html).not_to include('Second Location')
    end

    it 'filters by by_ipdb_id' do
      matching_machine = FactoryBot.create(:machine, name: 'Transformers', machine_group: nil, ipdb_id: 4321)
      FactoryBot.create(:location_machine_xref, location: @location, machine: matching_machine)

      post get_bounds_path, params: { boundsData: bounds_data, by_ipdb_id: [ 4321 ] }

      expect(list_html).to include(@location.name)
      expect(list_html).not_to include('Second Location')
    end

    it 'filters by by_machine_group_id, expanding to every machine in the group' do
      group = FactoryBot.create(:machine_group, name: 'Transformers')
      matching_machine = FactoryBot.create(:machine, name: 'Transformers (Pro)', machine_group: group)
      FactoryBot.create(:location_machine_xref, location: @location, machine: matching_machine)

      post get_bounds_path, params: { boundsData: bounds_data, by_machine_group_id: [ group.id ] }

      expect(list_html).to include(@location.name)
      expect(list_html).not_to include('Second Location')
    end

    it 'filters by by_is_stern_army, whatever its value' do
      @location.update!(is_stern_army: true)

      %w[1 true].each do |value|
        post get_bounds_path, params: { boundsData: bounds_data, by_is_stern_army: value }

        expect(json['features'].map { |f| f['id'] }).to eq([ @location.id ])
      end
    end

    it 'filters by by_machine_name, which region machine searches carry over when the map moves' do
      matching_machine = FactoryBot.create(:machine, name: 'Transformers', machine_group: nil)
      FactoryBot.create(:location_machine_xref, location: @location, machine: matching_machine)

      post get_bounds_path, params: { boundsData: bounds_data, by_machine_name: 'Transformers' }

      expect(json['features'].map { |f| f['id'] }).to eq([ @location.id ])
      expect(list_html).not_to include('Second Location')
    end
  end

  describe 'address geocoding', type: :request do
    before(:each) do
      # The test env uses null_store; this needs a real cache
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      # Its name mustn't contain the search text, or the fuzzy name match wins
      FactoryBot.create(:location, region: nil, name: 'Zip Spot', lat: 45.6008, lon: -122.7606)
    end

    it 'geocodes a repeated address once, so page turns and re-sorts do not use up the rate limit' do
      expect(Geocoder).to receive(:search).with('97203', lookup: :test).once.and_call_original

      25.times do |i|
        get map_location_data_path, params: { address: '97203', page: (i % 2) + 1 }
        expect(response.body).to include('Zip Spot')
      end
    end

    it 'still rate limits lookups of different addresses' do
      20.times { |i| get map_location_data_path, params: { address: "nowhere #{i}" } }

      expect(Geocoder).not_to receive(:search)
      get map_location_data_path, params: { address: '97203' }
      expect(response.body).not_to include('Zip Spot')
    end
  end

  describe 'canonical link', type: :request do
    let(:canonical) { %(<link href="https://www.example.com/map?by_location_id=#{@location.id}" rel="canonical">) }

    it 'points a region location page at the global map URL' do
      get "/portland", params: { by_location_id: @location.id, utf8: '✓' }

      expect(response.body).to include(canonical)
    end

    it 'points a global map location page at itself' do
      get map_path, params: { by_location_id: @location.id }

      expect(response.body).to include(canonical)
    end

    it 'is omitted when no location is selected' do
      get "/portland"

      expect(response.body).not_to include('rel="canonical"')
    end
  end

  describe 'machine page meta', type: :request do
    before(:each) do
      group = FactoryBot.create(:machine_group, name: 'Godzilla')
      @pro = FactoryBot.create(:machine, name: 'Godzilla (Pro)', manufacturer: 'Stern', year: 2021, machine_group: group)
      @premium = FactoryBot.create(:machine, name: 'Godzilla (Premium)', manufacturer: 'Stern', year: 2021, machine_group: group)
      FactoryBot.create(:location_machine_xref, location: @location, machine: @pro)
      FactoryBot.create(:location_machine_xref, location: @location, machine: @premium)
    end

    it 'titles a grouped machine page by group name and canonicalizes to the lowest machine id' do
      get map_path, params: { by_machine_id: @premium.id }

      expect(response.body).to include('<title>Godzilla - Where to Play - Pinball Map</title>')
      expect(response.body).to include('Where to play Godzilla (Stern, 2021) pinball. Pinball Map lists it at 1 location. Versions: Pro, Premium.')
      expect(response.body).to include(%(<link href="https://www.example.com/map?by_machine_id=#{@pro.id}" rel="canonical">))
    end

    it 'keeps the machine title when map results load' do
      FactoryBot.create(:location_machine_xref, location: FactoryBot.create(:location, region: @region), machine: @pro)

      get map_location_data_path, params: { by_machine_id: [ @premium.id ], by_at_least_n_machines: '', sort: 'massaged_name' }

      expect(response.body).to include('document.title = "Godzilla - Where to Play - Pinball Map"')
    end

    it 'keeps the machine title when the machine is at a single location' do
      get map_location_data_path, params: { by_machine_id: [ @premium.id ] }

      expect(response.body).to include('document.title = "Godzilla - Where to Play - Pinball Map"')
      expect(response.body).not_to include('var locationName')
    end

    it 'treats an ungrouped machine sent as by_machine_single_id as its machine page' do
      solo = FactoryBot.create(:machine, name: 'Medieval Madness', manufacturer: 'Williams', year: 1997, machine_group: nil)

      get map_path, params: { by_machine_single_id: [ solo.id ] }

      expect(response.body).to include('<title>Medieval Madness - Where to Play - Pinball Map</title>')
      expect(response.body).to include(%(<link href="https://www.example.com/map?by_machine_id=#{solo.id}" rel="canonical">))
    end

    it 'titles a single version of a grouped machine by its own name and canonicalizes to itself' do
      get map_path, params: { by_machine_single_id: [ @premium.id ] }

      expect(response.body).to include('<title>Godzilla (Premium) - Where to Play - Pinball Map</title>')
      expect(response.body).to include('Where to play Godzilla (Premium) (Stern, 2021) pinball. Pinball Map lists it at 1 location. Other versions: Pro.')
      expect(response.body).to include(%(<link href="https://www.example.com/map?by_machine_single_id=#{@premium.id}" rel="canonical">))

      get map_location_data_path, params: { by_machine_single_id: [ @premium.id ] }

      expect(response.body).to include('document.title = "Godzilla (Premium) - Where to Play - Pinball Map"')
    end

    it 'canonicalizes to the machine page when other filters are combined with the machine' do
      get map_path, params: { by_machine_id: @pro.id, by_city_name: 'Portland' }

      expect(response.body).to include('<title>Godzilla - Where to Play - Pinball Map</title>')
      expect(response.body).to include(%(<link href="https://www.example.com/map?by_machine_id=#{@pro.id}" rel="canonical">))
    end
  end

  describe 'region_init_load', type: :request do
    it 'links later pages to region_location_load rather than re-running the initial load' do
      51.times { |i| FactoryBot.create(:location, region: @region, name: "Region Spot #{i}") }

      post region_init_load_path, params: { region_id: @region.id }

      expect(response.body).to include('/region_location_load?')
      expect(response.body).to include('page=2')

      post '/region_location_load', params: { region_id: @region.id, results_init: 'false', page: 2 }

      expect(response.body).to include('Region Spot')
      expect(response.body.scan('class="search_result').size).to eq(2) # 52 locations, 50 per page
    end
  end

  describe 'Region auto-refresh', type: :feature, js: true do
    def user_moves_map(lng, lat, zoom)
      page.execute_script("map.fire('movestart', { originalEvent: new MouseEvent('mousedown') }); map.jumpTo({ center: [#{lng}, #{lat}], zoom: #{zoom} });")
    end

    it 'keeps the machine filter from a region search when the user moves the map' do
      machine = FactoryBot.create(:machine, name: 'Godzilla', machine_group: nil)
      FactoryBot.create(:location_machine_xref, machine: machine, location: FactoryBot.create(:location, region: @region, name: 'Has It Here', lat: 45.5905, lon: -122.7549))
      FactoryBot.create(:location_machine_xref, machine: machine, location: FactoryBot.create(:location, region: @region, name: 'Has It Far', lat: 45.0, lon: -121.0))
      FactoryBot.create(:location, region: @region, name: 'Lacks It Here', lat: 45.5910, lon: -122.7550)

      visit "/#{@region.name}"
      page.find('div#other_search_options button#machine_section_link').click
      select('Godzilla', from: 'by_machine_id')
      page.find('input#machine_search_button').click

      # The search covers the whole region
      expect(find('#search_results')).to have_content('Has It Far')
      expect(find('#search_results')).to have_content('Has It Here')
      expect(find('#search_results')).to have_no_content('Lacks It Here')

      # Moving the map narrows to the view, still filtered
      user_moves_map(-122.7549, 45.5905, 12)
      expect(find('#search_results')).to have_no_content('Has It Far')
      expect(find('#search_results')).to have_content('Has It Here')
      expect(find('#search_results')).to have_no_content('Lacks It Here')
    end

    it 'keeps the machine filter from a region direct link when the user moves the map' do
      machine = FactoryBot.create(:machine, name: 'Godzilla', machine_group: nil)
      FactoryBot.create(:location_machine_xref, machine: machine, location: FactoryBot.create(:location, region: @region, name: 'Has It Here', lat: 45.5905, lon: -122.7549))
      FactoryBot.create(:location_machine_xref, machine: machine, location: FactoryBot.create(:location, region: @region, name: 'Has It Far', lat: 45.0, lon: -121.0))
      FactoryBot.create(:location, region: @region, name: 'Lacks It Here', lat: 45.5910, lon: -122.7550)

      visit "/#{@region.name}/?by_machine_id=#{machine.id}"
      expect(find('#search_results')).to have_content('Has It Far')
      expect(find('#search_results')).to have_no_content('Lacks It Here')

      user_moves_map(-122.7549, 45.5905, 12)
      expect(find('#search_results')).to have_no_content('Has It Far')
      expect(find('#search_results')).to have_content('Has It Here')
      expect(find('#search_results')).to have_no_content('Lacks It Here')
    end
  end

  describe 'Regionless', type: :feature, js: true do
    it 'should perform a search on initial load' do
      visit '/map'

      sleep 1

      expect(page).to have_selector("#search_results")
      expect(page.body).to have_css('#intro_container', visible: true)
    end
    it 'should perform a search with no search criteria' do
      visit '/map'

      click_on 'location_search_button'

      sleep 1

      expect(page).to have_selector("#search_results")
      expect(page.body).to have_css('#intro_container', visible: false)
    end

    it 'only lets you search by one thing at a time, OR address + machine' do
      FactoryBot.create(:machine, name: 'Sass Pro')

      visit '/map'

      # typing in the search field clears hidden location/city fields
      page.execute_script("$('#by_location_id').val('99'); $('#by_city_name').val('Portland'); $('#by_state_name').val('OR');")
      fill_in('address', with: 'foo')
      expect(find('#by_location_id', visible: :hidden).value).to eq('')
      expect(find('#by_city_name', visible: :hidden).value).to eq('')
      expect(find('#by_state_name', visible: :hidden).value).to eq('')

      # typing an address does NOT clear machine selection (near + machine is a valid combo)
      page.find('#open_filter_modal_button').click
      page.find('#by_machine_select + .select2-container .select2-selection').click
      page.find('#by_machine_select + .select2-container .select2-search__field').set('Sass Pro')
      sleep 0.5
      page.find('.select2-results__option', text: /Sass Pro/).click
      page.find('.filter_modal_close').click
      fill_in('address', with: 'foo')
      expect(page.execute_script("return $('#by_machine_select').val()")).to_not eq([])

      # selecting a machine via select2 marks by_location_id and the stale
      # address text for invalidation, but doesn't clear them until Apply
      # is actually submitted - filters shouldn't take effect while the
      # modal is still open
      page.execute_script("$('#by_location_id').val('99'); $('#address').val('Marc\\'s Bar'); $('#by_machine_select').val(null).trigger('change');")
      page.find('#open_filter_modal_button').click
      page.find('#by_machine_select + .select2-container .select2-selection').click
      page.find('#by_machine_select + .select2-container .select2-search__field').set('Sass Pro')
      sleep 0.5
      page.find('.select2-results__option', text: /Sass Pro/).click
      expect(find('#by_location_id', visible: :hidden).value).to eq('99')
      expect(find('#address').value).to eq("Marc's Bar")

      # once Apply is submitted, the stale location fields are cleared so
      # the search doesn't fall back to an unbounded fuzzy name match on
      # whatever venue was previously searched
      page.find('.apply_filters_button').click
      sleep 0.5
      expect(find('#by_location_id', visible: :hidden).value).to eq('')
      expect(find('#address').value).to eq('')
    end

    it 'selecting a specific location from autocomplete clears all active filters' do
      FactoryBot.create(:machine, name: 'Sass Pro')

      visit '/map'

      sleep 1

      # Apply a machine filter
      page.find('#open_filter_modal_button').click
      page.find('#by_machine_select + .select2-container .select2-selection').click
      page.find('#by_machine_select + .select2-container .select2-search__field').set('Sass Pro')
      sleep 0.5
      page.find('.select2-results__option', text: /Sass Pro/).click
      page.find('.filter_modal_close').click
      expect(page.execute_script("return $('#by_machine_select').val()")).to_not be_empty

      # Simulate selecting a specific location from the address autocomplete (not a city)
      page.execute_script("$('#address').autocomplete('instance')._trigger('select', null, { item: { type: 'location', id: 42, name: 'Rip City' } });")

      expect(page.execute_script("return $('#by_machine_select').val()")).to be_empty
      expect(page.find('#clear_filters_button', visible: :all)['style']).to include('display: none')
    end

    it 'lets you search by address and machine and respects if you change or clear out the machine search value' do
      rip_city_location = FactoryBot.create(:location, region: nil, name: 'Rip City', zip: '97203', lat: 45.590502800000, lon: -122.754940100000)
      no_way_location = FactoryBot.create(:location, region: nil, name: 'No Way', zip: '97203', lat: 45.593049200000, lon: -122.732620200000)
      FactoryBot.create(:location, region: nil, name: 'Far Off', city: 'Seattle', state: 'WA', zip: '98121', lat: 47.61307324803172, lon: -122.34479886878611)
      FactoryBot.create(:location_machine_xref, location: rip_city_location, machine: FactoryBot.create(:machine, name: 'Sass Pro'))
      FactoryBot.create(:location_machine_xref, location: no_way_location, machine: FactoryBot.create(:machine, name: 'Bawb Premium'))

      visit '/map'

      fill_in('address', with: '97203')
      page.find('#open_filter_modal_button').click
      page.find('#by_machine_select + .select2-container .select2-selection').click
      page.find('#by_machine_select + .select2-container .select2-search__field').set('Sass Pro')
      sleep 0.5
      page.find('.select2-results__option', text: /Sass Pro/).click
      page.find('.filter_modal_close').click

      click_on 'location_search_button'
      sleep 1

      expect(find('#search_results')).to have_content('Rip City')
      expect(find('#search_results')).to_not have_content('No Way')
      expect(page.body).to have_css('#intro_container', visible: false)

      fill_in('address', with: '97203')
      page.find('#open_filter_modal_button').click
      page.find('.select2-selection__choice__remove').click
      page.find('#by_machine_select + .select2-container .select2-selection').click
      page.find('#by_machine_select + .select2-container .select2-search__field').set('Bawb Premium')
      sleep 0.5
      page.find('.select2-results__option', text: /Bawb Premium/).click
      page.find('.filter_modal_close').click

      click_on 'location_search_button'
      sleep 1

      expect(find('#search_results')).to_not have_content('Rip City')
      expect(find('#search_results')).to have_content('No Way')

      page.find('#open_filter_modal_button').click
      page.find('.clear_filters_button').click
      page.find('.filter_modal_close').click

      fill_in('address', with: '97203')
      click_on 'location_search_button'
      sleep 1

      expect(find('#search_results')).to have_content('Rip City')
      expect(find('#search_results')).to have_content('No Way')

      fill_in('address', with: 'Seattle')
      page.execute_script %{ $('#address').trigger('focus') }
      page.execute_script %{ $('#address').trigger('keydown') }
      find(:xpath, '//div[contains(text(), "Seattle, WA")]').click

      click_on 'location_search_button'
      sleep 0.5

      expect(find('#search_results')).to have_content('Far Off')

      fill_in('address', with: '97203')
      click_on 'location_search_button'
      sleep 1

      expect(find('#search_results')).to have_content('Rip City')
      expect(find('#search_results')).to have_content('No Way')
    end

    it 'lets you clear search input values with the clearButton x and starts a fresh search' do
      rip_city_location = FactoryBot.create(:location, region: nil, name: 'Rip City', zip: '97203', lat: 45.590502800000, lon: -122.754940100000)
      no_way_location = FactoryBot.create(:location, region: nil, name: 'No Way', zip: '97203', lat: 45.593049200000, lon: -122.732620200000)
      FactoryBot.create(:location, region: nil, name: 'Far Off', city: 'Seattle', state: 'WA', zip: '98121', lat: 47.61307324803172, lon: -122.34479886878611)
      FactoryBot.create(:location_machine_xref, location: rip_city_location, machine: FactoryBot.create(:machine, name: 'Sass Pro'))
      FactoryBot.create(:location_machine_xref, location: no_way_location, machine: FactoryBot.create(:machine, name: 'Bawb Premium'))

      visit '/map'

      sleep 1

      # simulate selecting Rip City from autocomplete
      page.execute_script("$('#by_location_id').val('#{rip_city_location.id}'); $('#address').val('Rip City'); document.getElementById('clearButton2').style.display = 'block';")

      click_on 'location_search_button'

      sleep 1

      expect(find('#search_results')).to have_content('Rip City')
      expect(find('#search_results')).to_not have_content('No Way')
      expect(find('#search_results')).to_not have_content('Far Off')

      page.find('#clearButton2', visible: false).click

      # A single result zooms the map right in, and a search with no address
      # covers the current view, so widen it first
      page.execute_script("map.jumpTo({ center: [-122.6, 46.5], zoom: 6 });")

      click_on 'location_search_button'

      sleep 1

      expect(find('#search_results')).to have_content('Rip City')
      expect(find('#search_results')).to have_content('No Way')
      expect(find('#search_results')).to have_content('Far Off')
    end

    describe 'auto-refresh' do
      # The map fires movestart with the originating DOM event for user
      # gestures. Simulate that, then move the map.
      def user_moves_map(lng, lat, zoom)
        page.execute_script("map.fire('movestart', { originalEvent: new MouseEvent('mousedown') }); map.jumpTo({ center: [#{lng}, #{lat}], zoom: #{zoom} });")
      end

      def request_counts
        page.evaluate_script('[markersRequestSeq, listRequestSeq]')
      end

      before(:each) do
        FactoryBot.create(:location, region: nil, name: 'Rip City', lat: 45.5905, lon: -122.7549)
        FactoryBot.create(:location, region: nil, name: 'Far Off', city: 'Seattle', lat: 47.6130, lon: -122.3447)
        FactoryBot.create(:location, region: nil, name: 'Pub Place', city: 'London', lat: 51.5072, lon: -0.1276)

        visit '/map'
        sleep 1

        user_moves_map(-122.5, 46.6, 6)
        sleep 1 # let the debounced refresh finish
        expect(find('#search_results')).to have_content('Far Off')
      end

      it 'refreshes results after the user moves the map, but not after programmatic moves' do
        page.execute_script('map.jumpTo({ center: [-122.7549, 45.5905], zoom: 12 });')
        sleep 1
        expect(find('#search_results')).to have_content('Far Off')

        user_moves_map(-122.7549, 45.5905, 12)
        expect(find('#search_results')).to have_no_content('Far Off')
        expect(find('#search_results')).to have_content('Rip City')
      end

      it 'keeps a link-only filter (by_is_stern_army) when the map moves, until filters are cleared' do
        FactoryBot.create(:location, region: nil, name: 'Army Base', lat: 45.5910, lon: -122.7550, is_stern_army: true)

        visit '/map?by_is_stern_army=true'
        expect(find('#search_results')).to have_content('Army Base')
        expect(find('#search_results')).to have_no_content('Rip City')

        user_moves_map(-122.7549, 45.5905, 12)
        sleep 1
        expect(find('#search_results')).to have_content('Army Base')
        expect(find('#search_results')).to have_no_content('Rip City')

        find('#clear_filters_button').click
        expect(find('#search_results')).to have_content('Rip City')
        expect(find('#search_results')).to have_content('Army Base')
      end

      it 'reuses the markers when zooming in within the area they were loaded for' do
        # Outside the area loaded so far: markers are fetched
        markers_before, = request_counts
        user_moves_map(-0.1276, 51.5072, 6)
        expect(find('#search_results')).to have_content('Pub Place')
        expect(request_counts.first).to eq(markers_before + 1)

        # Zoomed in within it: only the list is fetched
        markers_before, list_before = request_counts
        user_moves_map(-0.1276, 51.5072, 10)
        sleep 1
        expect(request_counts).to eq([ markers_before, list_before + 1 ])
        expect(find('#search_results')).to have_content('Pub Place')
      end

      it 'keeps a single-result detail with unsaved input, and replaces it once the input is cleared' do
        user_moves_map(-0.1276, 51.5072, 12)
        expect(page).to have_css('#search_results .search_result > .location_detail')
        expect(find('#search_results')).to have_content('Pub Place')

        # The detail's forms load on demand; stand in for one
        page.execute_script("$('#search_results .search_result > .location_detail').append('<textarea id=\"draft\"></textarea>'); $('#draft').val('Flipper is sticky');")
        user_moves_map(-122.7549, 45.5905, 12)
        sleep 1
        expect(find('#search_results')).to have_content('Pub Place')
        expect(find('#search_results')).to have_no_content('Rip City')

        page.execute_script("$('#draft').val('')")
        user_moves_map(-122.7550, 45.5906, 12)
        expect(find('#search_results')).to have_content('Rip City')
      end

      it 'closes the activity and events panels when the user moves the map' do
        FactoryBot.create(:event, location: Location.find_by(name: 'Rip City'), name: 'Monday Strikes', start_date: Date.new(2030, 1, 7), end_date: Date.new(2030, 1, 7))

        page.execute_script("$('#map_events_button').click()")
        expect(find('#map_events_container')).to have_content('Monday Strikes')
        user_moves_map(-122.7549, 45.5905, 12)
        expect(page).to have_no_content('Monday Strikes')
        expect(find('#map_events_container', visible: :all).native.property('innerHTML').strip).to eq('')

        page.execute_script("$('#map_activity_button').click()")
        expect(find('#map_activity_container')).to have_content('No recent edits within the map view')
        user_moves_map(-122.7550, 45.5906, 12)
        expect(page).to have_no_content('No recent edits within the map view')
      end

      it 'keeps a panel closed when its response arrives after a pan closed it' do
        page.execute_script("$('#map_activity_button').click(); closeActivity();")
        sleep 1
        expect(page).to have_no_content('No recent edits within the map view')
      end

      it 'replaces an untouched single-result detail when the map moves' do
        user_moves_map(-0.1276, 51.5072, 12)
        expect(page).to have_css('#search_results .search_result > .location_detail')

        user_moves_map(-122.7549, 45.5905, 12)
        expect(find('#search_results')).to have_content('Rip City')
        expect(find('#search_results')).to have_no_content('Pub Place')
      end
    end

    it 'lets you filter by location type and number of machines with address and machine name' do
      church_type = FactoryBot.create(:location_type, id: 4, name: 'church')
      lounge_type = FactoryBot.create(:location_type, id: 5, name: 'lounge')
      cleo = FactoryBot.create(:location, id: 38, zip: '97203', lat: 45.590502800000, lon: -122.754940100000, name: 'Cleo', location_type: church_type)
      bawb = FactoryBot.create(:location, id: 39, zip: '97203', lat: 45.593049200000, lon: -122.732620200000, name: 'Bawb')
      sass = FactoryBot.create(:location, id: 40, zip: '97203', lat: 45.593049200000, lon: -122.732620200000, name: 'Sass', location_type: lounge_type)
      jolene = FactoryBot.create(:location, id: 41, zip: '97203', lat: 45.593049200000, lon: -122.732620200000, name: 'Jolene', location_type: lounge_type)
      FactoryBot.create(:location_machine_xref, location: sass, machine: FactoryBot.create(:machine, name: 'Solomon', machine_group: nil))

      5.times do |index|
        FactoryBot.create(:location_machine_xref, machine: FactoryBot.create(:machine, id: 1111 + index, name: 'machine ' + index.to_s), location: cleo)
      end

      25.times do |index|
        FactoryBot.create(:location_machine_xref, machine: FactoryBot.create(:machine, id: 2222 + index, name: 'machine ' + index.to_s), location: sass)
      end

      5.times do |index|
        FactoryBot.create(:location_machine_xref, machine: FactoryBot.create(:machine, id: 3333 + index, name: 'machine ' + index.to_s), location: jolene)
      end

      visit '/map'

      sleep 1

      fill_in('address', with: '97203')

      page.find('#open_filter_modal_button').click
      page.find('#by_type_id + .select2 .selection').click
      select('church', from: 'by_type_id[]')
      page.find('.filter_modal_close').click

      click_on 'location_search_button'

      sleep 1

      expect(page).to have_content('Cleo')
      expect(page).to_not have_content('Bawb')
      expect(page).to_not have_content('Sass')

      visit '/map'

      sleep 1

      fill_in('address', with: '97203')

      page.find('#open_filter_modal_button').click
      page.find('#by_type_id + .select2 .selection').click
      select('lounge', from: 'by_type_id[]')
      page.find('.filter_modal_close').click

      click_on 'location_search_button'

      sleep 1

      expect(page).to_not have_content('Cleo')
      expect(page).to_not have_content('Bawb')
      expect(page).to have_content('Sass')
      expect(page).to have_content('Jolene')

      visit '/map'

      sleep 1

      fill_in('address', with: '97203')

      page.find('#open_filter_modal_button').click
      page.find('#n_machines_10').click
      page.find('.filter_modal_close').click

      click_on 'location_search_button'

      sleep 1

      expect(page).to_not have_content('Cleo')
      expect(page).to_not have_content('Bawb')
      expect(page).to have_content('Sass')

      visit '/map'

      sleep 1

      page.find('#open_filter_modal_button').click
      page.find('#by_machine_select + .select2-container .select2-selection').click
      page.find('#by_machine_select + .select2-container .select2-search__field').set('Solomon')
      sleep 0.5
      page.find('.select2-results__option', text: /Solomon/).click
      page.find('#by_type_id + .select2 .selection').click
      select('lounge', from: 'by_type_id[]')
      page.find('#n_machines_10').click
      page.find('.filter_modal_close').click

      click_on 'location_search_button'

      sleep 1

      expect(page).to_not have_content('Cleo')
      expect(page).to_not have_content('Bawb')
      expect(page).to have_content('Sass')

      visit '/map'

      sleep 1

      page.find('#open_filter_modal_button').click
      page.find('#by_type_id + .select2 .selection').click
      select('lounge', from: 'by_type_id[]')
      page.find('#n_machines_10').click
      page.find('.filter_modal_close').click

      click_on 'location_search_button'

      sleep 1

      expect(page).to_not have_content('Cleo')
      expect(page).to_not have_content('Bawb')
      expect(page).to have_content('Sass')

      visit '/map?by_type_id[]=4'

      sleep 1

      expect(page).to have_content('Cleo')
      expect(page).to_not have_content('Bawb')
      expect(page).to_not have_content('Sass')

      visit '/map?by_at_least_n_machines=5'

      sleep 1

      expect(page).to have_content('Cleo')
      expect(page).to_not have_content('Bawb')
      expect(page).to have_content('Sass')
    end

    it 'shows and hides the clear filters button based on filter state' do
      church_type = FactoryBot.create(:location_type, name: 'church')
      FactoryBot.create(:machine, name: 'Sass Pro')

      visit '/map'
      sleep 1

      expect(page).to have_css('#clear_filters_button', visible: :hidden)

      # visible after selecting a machine
      page.find('#open_filter_modal_button').click
      page.find('#by_machine_select + .select2-container .select2-selection').click
      page.find('#by_machine_select + .select2-container .select2-search__field').set('Sass Pro')
      sleep 0.5
      page.find('.select2-results__option', text: /Sass Pro/).click
      page.find('.filter_modal_close').click

      expect(page).to have_css('#clear_filters_button', visible: true)

      # clicking X clears filters and hides the button
      page.find('#clear_filters_button').click
      sleep 1

      expect(page).to have_css('#clear_filters_button', visible: :hidden)

      # visible after selecting a location type
      page.find('#open_filter_modal_button').click
      page.find('#by_type_id + .select2 .selection').click
      select('church', from: 'by_type_id[]')
      page.find('.filter_modal_close').click

      expect(page).to have_css('#clear_filters_button', visible: true)

      # modal Clear button also hides the X button
      page.find('#open_filter_modal_button').click
      page.find('.clear_filters_button').click

      expect(page).to have_css('#clear_filters_button', visible: :hidden)

      # visible when page loads with filter params in the URL
      visit '/map?by_at_least_n_machines=5'
      sleep 1

      expect(page).to have_css('#clear_filters_button', visible: true)

      # visible when EM machine type filter is active
      visit '/map'
      sleep 1

      page.find('#open_filter_modal_button').click
      page.find('#em_toggle').click
      page.find('.filter_modal_close').click

      expect(page).to have_css('#clear_filters_button', visible: true)

      # modal Clear resets EM filter
      page.find('#open_filter_modal_button').click
      page.find('.clear_filters_button').click

      expect(page).to have_css('#clear_filters_button', visible: :hidden)

      # visible when IC active filter is set (modal is still open after Clear)
      page.find('#ic_toggle').click
      page.find('.filter_modal_close').click

      expect(page).to have_css('#clear_filters_button', visible: true)
    end

    it 'select all link selects all location types and shows clear filters button' do
      FactoryBot.create(:location_type, name: 'bar')
      FactoryBot.create(:location_type, name: 'arcade')

      visit '/map'
      sleep 1

      expect(page).to have_css('#clear_filters_button', visible: :hidden)

      page.find('#open_filter_modal_button').click
      page.find('#select_all_location_types').click

      selected = page.find('#by_type_id', visible: :all).all('option:checked').map(&:text)
      expect(selected).to include('bar', 'arcade')
      page.find('.filter_modal_close').click

      expect(page).to have_css('#clear_filters_button', visible: true)
    end

    it 'shows single version toggle if machine is in a group and respects single version filter' do
      @machine_group = FactoryBot.create(:machine_group)
      rip_city_location = FactoryBot.create(:location, region: nil, name: 'Rip City', zip: '97203', lat: 45.590502800000, lon: -122.754940100000)
      rose_city_location = FactoryBot.create(:location, region: nil, name: 'Rose City', zip: '97203', lat: 45.590502800000, lon: -122.754940100000)
      FactoryBot.create(:location_machine_xref, location: rip_city_location, machine: FactoryBot.create(:machine, name: 'Sass', machine_group: nil))
      FactoryBot.create(:location_machine_xref, location: rip_city_location, machine: FactoryBot.create(:machine, name: 'Dude Pro', machine_group: @machine_group))
      FactoryBot.create(:location_machine_xref, location: rose_city_location, machine: FactoryBot.create(:machine, name: 'Dude Plus', machine_group: @machine_group))

      visit '/map'

      page.find('#open_filter_modal_button').click
      page.find('#by_machine_select + .select2-container .select2-selection').click
      page.find('#by_machine_select + .select2-container .select2-search__field').set('Sass')
      sleep 0.5
      page.find('.select2-results__option', text: /\ASass\z/).click

      sleep 1

      expect(page.body).to have_css('#single_hide', visible: false)

      visit '/map'

      page.find('#open_filter_modal_button').click
      page.find('#by_machine_select + .select2-container .select2-selection').click
      page.find('#by_machine_select + .select2-container .select2-search__field').set('Dude Pro')
      sleep 0.5
      page.find('.select2-results__option', text: /Dude Pro/).click

      expect(page).to have_css('#single_hide', visible: true)

      page.find('.filter_modal_close').click

      click_on 'location_search_button'

      sleep 1

      expect(find('#search_results')).to have_content('Rip')
      expect(find('#search_results')).to have_content('Rose')

      page.find('#open_filter_modal_button').click
      page.find('#selected_version_toggle').click
      page.find('.filter_modal_close').click

      click_on 'location_search_button'

      sleep 1

      expect(find('#search_results')).to have_content('Rip')
      expect(find('#search_results')).to_not have_content('Rose')
    end

    it 'shows IC version toggle for ic_eligible machine and respects IC filter' do
      ic_machine = FactoryBot.create(:machine, name: 'IC Wizard', ic_eligible: true, machine_group: nil)
      ic_location = FactoryBot.create(:location, region: nil, name: 'IC Rip City', zip: '97203', lat: 45.590502800000, lon: -122.754940100000)
      no_ic_location = FactoryBot.create(:location, region: nil, name: 'No IC City', zip: '97203', lat: 45.593049200000, lon: -122.732620200000)
      FactoryBot.create(:location_machine_xref, location: ic_location, machine: ic_machine, ic_enabled: true)
      FactoryBot.create(:location_machine_xref, location: no_ic_location, machine: ic_machine, ic_enabled: false)

      visit '/map'

      page.find('#open_filter_modal_button').click
      page.find('#by_machine_select + .select2-container .select2-selection').click
      page.find('#by_machine_select + .select2-container .select2-search__field').set('IC Wizard')
      sleep 0.5
      page.find('.select2-results__option', text: /IC Wizard/).click

      expect(page).to have_css('#ic_eligible_hide', visible: true)

      page.find('.filter_modal_close').click
      click_on 'location_search_button'
      sleep 1

      expect(find('#search_results')).to have_content('IC Rip City')
      expect(find('#search_results')).to have_content('No IC City')

      page.find('#open_filter_modal_button').click
      page.find('#has_ic_version_toggle').click
      page.find('.filter_modal_close').click

      click_on 'location_search_button'
      sleep 1

      expect(find('#search_results')).to have_content('IC Rip City')
      expect(find('#search_results')).to_not have_content('No IC City')
    end

    it 'filters by EM machine type' do
      em_location = FactoryBot.create(:location, region: nil, name: 'EM Hall', zip: '97203', lat: 45.590502800000, lon: -122.754940100000)
      ss_location = FactoryBot.create(:location, region: nil, name: 'SS Hall', zip: '97203', lat: 45.593049200000, lon: -122.732620200000)
      FactoryBot.create(:location_machine_xref, location: em_location, machine: FactoryBot.create(:machine, name: 'Electro Wizard', machine_type: 'em', machine_group: nil))
      FactoryBot.create(:location_machine_xref, location: ss_location, machine: FactoryBot.create(:machine, name: 'Solid State Game', machine_type: 'ss', machine_group: nil))

      visit '/map'
      sleep 1

      page.find('#open_filter_modal_button').click
      page.find('#em_toggle').click
      page.find('.apply_filters_button').click

      sleep 1

      expect(page).to have_content('EM Hall')
      expect(page).to_not have_content('SS Hall')
    end

    it 'filters by IC active location' do
      ic_location = FactoryBot.create(:location, region: nil, name: 'IC Venue', zip: '97203', ic_active: true, lat: 45.590502800000, lon: -122.754940100000)
      no_ic_location = FactoryBot.create(:location, region: nil, name: 'Non IC Venue', zip: '97203', ic_active: false, lat: 45.593049200000, lon: -122.732620200000)
      FactoryBot.create(:location_machine_xref, location: ic_location, machine: FactoryBot.create(:machine, name: 'IC Active Machine', machine_group: nil))
      FactoryBot.create(:location_machine_xref, location: no_ic_location, machine: FactoryBot.create(:machine, name: 'Regular Machine', machine_group: nil))

      visit '/map'
      sleep 1

      page.find('#open_filter_modal_button').click
      page.find('#ic_toggle').click
      page.find('.apply_filters_button').click

      sleep 1

      expect(page).to have_content('IC Venue')
      expect(page).to_not have_content('Non IC Venue')
    end

    it 'filters by operator' do
      operator = FactoryBot.create(:operator, name: 'Fun Operators')
      op_location = FactoryBot.create(:location, region: nil, name: 'Operator Venue', zip: '97203', operator: operator, lat: 45.590502800000, lon: -122.754940100000)
      other_location = FactoryBot.create(:location, region: nil, name: 'Other Venue', zip: '97203', lat: 45.593049200000, lon: -122.732620200000)
      FactoryBot.create(:location_machine_xref, location: op_location, machine: FactoryBot.create(:machine, name: 'Op Machine', machine_group: nil))
      FactoryBot.create(:location_machine_xref, location: other_location, machine: FactoryBot.create(:machine, name: 'Other Machine', machine_group: nil))

      visit '/map'
      sleep 1

      page.find('#open_filter_modal_button').click
      page.find('#by_operator_id + .select2 .selection').click
      page.find('.select2-search--dropdown .select2-search__field').set('Fun')
      sleep 0.5
      page.find('.select2-results__option', text: /Fun Operators/).click
      page.find('.apply_filters_button').click

      sleep 1

      expect(page).to have_content('Operator Venue')
      expect(page).to_not have_content('Other Venue')
    end

    it 'filters by machine year range' do
      early_location = FactoryBot.create(:location, region: nil, name: 'Early Bird', zip: '97203', lat: 45.590502800000, lon: -122.754940100000)
      late_location = FactoryBot.create(:location, region: nil, name: 'Late Bloomer', zip: '97203', lat: 45.593049200000, lon: -122.732620200000)
      FactoryBot.create(:location_machine_xref, location: early_location, machine: FactoryBot.create(:machine, name: 'Vintage Game', year: 1975, machine_group: nil))
      FactoryBot.create(:location_machine_xref, location: late_location, machine: FactoryBot.create(:machine, name: 'Modern Game', year: 2020, machine_group: nil))

      visit '/map'
      sleep 1

      page.find('#open_filter_modal_button').click
      select '2020', from: 'by_machine_year_gte'
      page.find('.apply_filters_button').click

      sleep 1

      expect(page).to have_content('Late Bloomer')
      expect(page).to_not have_content('Early Bird')

      visit '/map'
      sleep 1

      page.find('#open_filter_modal_button').click
      select '1975', from: 'by_machine_year_lte'
      page.find('.apply_filters_button').click

      sleep 1

      expect(page).to have_content('Early Bird')
      expect(page).to_not have_content('Late Bloomer')
    end

    it 'respects user_faved filter' do
      user = FactoryBot.create(:user)
      login(user)

      FactoryBot.create(:user_fave_location, user: user, location: FactoryBot.create(:location, name: 'Foo'))
      FactoryBot.create(:user_fave_location, user: user, location: FactoryBot.create(:location, name: 'Bar'))
      FactoryBot.create(:user_fave_location, location: FactoryBot.create(:location, name: 'Baz'))

      visit "/map?user_faved=#{user.id}"
      sleep 1

      expect(page.body).to have_content('Foo')
      expect(page.body).to have_content('Bar')
      expect(page.body).to_not have_content('Baz')
    end

    it 'hides the saved filter toggle from logged-out users' do
      visit '/map'
      sleep 1

      page.find('#open_filter_modal_button').click

      expect(page).to_not have_css('#my_saved_toggle')
    end

    it 'filters to saved locations via My Saved toggle' do
      user = FactoryBot.create(:user)
      login(user)

      faved_location = FactoryBot.create(:location, name: 'Pinball Palace', zip: '97203', lat: 45.590502800000, lon: -122.754940100000)
      other_location = FactoryBot.create(:location, name: 'Other Arcade', zip: '97203', lat: 45.593049200000, lon: -122.732620200000)
      FactoryBot.create(:location_machine_xref, location: faved_location, machine: FactoryBot.create(:machine, name: 'Faved Game', machine_group: nil))
      FactoryBot.create(:location_machine_xref, location: other_location, machine: FactoryBot.create(:machine, name: 'Other Game', machine_group: nil))
      FactoryBot.create(:user_fave_location, user: user, location: faved_location)

      visit '/map'
      sleep 1

      fill_in('address', with: '97203')
      page.find('#open_filter_modal_button').click
      page.find('#my_saved_toggle').click
      page.find('.apply_filters_button').click
      sleep 1

      expect(page).to have_content('Pinball Palace')
      expect(page).to_not have_content('Other Arcade')
    end

    it 'shows clear filters button when My Saved is active and resets it on clear' do
      user = FactoryBot.create(:user)
      login(user)

      visit '/map'
      sleep 1

      page.find('#open_filter_modal_button').click
      page.find('#my_saved_toggle').click
      page.find('.filter_modal_close').click

      expect(page).to have_css('#clear_filters_button', visible: true)

      page.find('#open_filter_modal_button').click
      page.find('.clear_filters_button').click

      expect(page).to have_css('#clear_filters_button', visible: :hidden)
      expect(page).to have_css('#all_saved_toggle.active')
      expect(page).to_not have_css('#my_saved_toggle.active')
    end

    it 'restores My Saved toggle from user_faved URL param' do
      user = FactoryBot.create(:user)
      login(user)

      faved_location = FactoryBot.create(:location, name: 'Saved Spot', zip: '97203', lat: 45.590502800000, lon: -122.754940100000)
      FactoryBot.create(:location, name: 'Other Spot', zip: '97203', lat: 45.593049200000, lon: -122.732620200000)
      FactoryBot.create(:location_machine_xref, location: faved_location, machine: FactoryBot.create(:machine, name: 'Deep Link Game', machine_group: nil))
      FactoryBot.create(:user_fave_location, user: user, location: faved_location)

      visit '/map?user_faved=1'
      sleep 1

      expect(page).to have_css('#my_saved_toggle.active', visible: false)
      expect(page).to have_css('#clear_filters_button', visible: true)
      expect(page).to have_content('Saved Spot')
      expect(page).to_not have_content('Other Spot')
    end

    describe 'life list filter' do
      before(:each) do
        @user = FactoryBot.create(:user)
        @played = FactoryBot.create(:machine, name: 'Played Game', machine_group: nil)
        @unplayed = FactoryBot.create(:machine, name: 'Unplayed Game', machine_group: nil)
        @other_unplayed = FactoryBot.create(:machine, name: 'Another Unplayed Game', machine_group: nil)

        finished = FactoryBot.create(:location, name: 'Finished Arcade', zip: '97203', lat: 45.5905028, lon: -122.7549401)
        fresh = FactoryBot.create(:location, name: 'Fresh Arcade', zip: '97203', lat: 45.5930492, lon: -122.7326202)
        FactoryBot.create(:location_machine_xref, location: finished, machine: @played)
        FactoryBot.create(:location_machine_xref, location: fresh, machine: @played)
        FactoryBot.create(:location_machine_xref, location: fresh, machine: @unplayed)
      end

      it 'filters by the toggle, and shows everything again when cleared' do
        FactoryBot.create(:user_machine_xref, user: @user, machine: @played)
        login(@user)
        visit '/map'
        expect(page).to have_content('Finished Arcade')

        page.find('#open_filter_modal_button').click
        page.find('#not_in_life_list_toggle').click
        page.find('.apply_filters_button').click

        expect(page).to_not have_content('Finished Arcade')
        expect(page).to have_content('Fresh Arcade')
        expect(page).to have_current_path(/not_in_life_list=1(&|\z)/, url: true)

        page.find('#clear_filters_button').click

        expect(page).to have_content('Finished Arcade')
        expect(page).to have_css('#all_life_list_toggle.active', visible: :all)
      end

      it "opens a shared link on the nearby map, using the viewer's own list" do
        FactoryBot.create(:user_machine_xref, machine: @unplayed)
        FactoryBot.create(:user_machine_xref, user: @user, machine: @played)
        login(@user)
        visit '/map?not_in_life_list=1'

        expect(page).to have_content('Fresh Arcade')
        expect(page).to_not have_content('Finished Arcade')
        expect(page).to have_css('#not_in_life_list_toggle.active', visible: :all)
        expect(page).to_not have_css('#intro_container')
      end

      it 'stays applied when the user zooms out from the nearby map' do
        FactoryBot.create(:user_machine_xref, user: @user, machine: @played)
        FactoryBot.create(:location_machine_xref, machine: @played, location: FactoryBot.create(:location, name: 'Far Finished', lat: 48.85, lon: 2.35))
        FactoryBot.create(:location_machine_xref, machine: @unplayed, location: FactoryBot.create(:location, name: 'Far Fresh', lat: 48.86, lon: 2.36))
        login(@user)
        visit '/map?not_in_life_list=1'
        expect(page).to have_content('Fresh Arcade')
        expect(page).to_not have_content('Far Fresh')

        page.execute_script("map.fire('movestart', { originalEvent: new MouseEvent('mousedown') }); map.jumpTo({ center: [-60, 45], zoom: 1 });")

        expect(page).to have_content('Far Fresh')
        expect(page).to have_content('Fresh Arcade')
        expect(page).to_not have_content('Far Finished')
        expect(page).to_not have_content('Finished Arcade')
      end

      it 'combines with another filter from the URL' do
        FactoryBot.create(:user_machine_xref, user: @user, machine: @played)
        elsewhere = FactoryBot.create(:location, name: 'Elsewhere Arcade', lat: 45.5950, lon: -122.7400)
        FactoryBot.create(:location_machine_xref, location: elsewhere, machine: @other_unplayed)
        login(@user)
        visit "/map?by_machine_single_id[]=#{@played.id}&not_in_life_list=1"

        expect(page).to have_content('Fresh Arcade')
        expect(page).to_not have_content('Finished Arcade')
        expect(page).to_not have_content('Elsewhere Arcade')
      end

      it 'disables the toggle and ignores the param when the life list is empty' do
        login(@user)
        visit '/map?not_in_life_list=1'
        expect(page).to have_content('Finished Arcade')

        page.find('#open_filter_modal_button').click

        expect(page).to have_css('#not_in_life_list_toggle:disabled')
        expect(page).to have_css('#all_life_list_toggle.active')
        expect(page).to have_css('#empty_life_list_hint a')
      end

      it 'is hidden and ignored when signed out' do
        visit '/map?not_in_life_list=1'
        expect(page).to have_content('Finished Arcade')

        page.find('#open_filter_modal_button').click

        expect(page).to_not have_css('#not_in_life_list_toggle')
      end
    end

    it 'filters by opdb_id URL param on initial load and keeps the filter after the map bounds reload' do
      machine = FactoryBot.create(:machine, name: 'Deep Link Game', opdb_id: 'GweeP-MW95j', machine_group: nil)
      matching_location = FactoryBot.create(:location, name: 'OPDB Spot', zip: '97203', lat: 45.590502800000, lon: -122.754940100000)
      FactoryBot.create(:location, name: 'Other Spot', zip: '97203', lat: 45.593049200000, lon: -122.732620200000)
      FactoryBot.create(:location_machine_xref, location: matching_location, machine: machine)

      visit "/map?by_opdb_id=#{machine.opdb_id}"
      sleep 1

      expect(page).to have_content('OPDB Spot')
      expect(page).to_not have_content('Other Spot')
    end

    it 'lets you search by address -- displays "Not Found" if no results' do
      FactoryBot.create(:location, region: nil, name: 'Troy', zip: '48098', lat: 42.5925, lon: 83.1756)

      visit '/map'

      sleep 1

      fill_in('address', with: '97203')

      click_on 'location_search_button'

      sleep 1

      expect(page).to have_content("No results in the current map view.\nZoom out - move the map - change your filters - try again.")
    end

    it 'location autocomplete select ensures you only search by a single location' do
      FactoryBot.create(:location, region: nil, name: 'Rip City Retail SW')
      FactoryBot.create(:location, region: nil, name: 'Rip City Retail', city: 'Portland', state: 'OR')

      visit '/map'

      sleep 1

      fill_in('address', with: 'Rip')
      page.execute_script %{ $('#address').trigger('focus') }
      page.execute_script %{ $('#address').trigger('keydown') }
      find(:xpath, '//div[text()="Rip City Retail (Portland, OR)"]').click

      sleep 1

      expect(find('#search_results')).to have_content('Rip City Retail')
      expect(find('#search_results')).to_not have_content('Rip City Retail SW')
    end

    it 'machine search blanks out machine selection when you search by location name' do
      rip_location = FactoryBot.create(:location, region: nil, name: 'Rip City Retail SW', lat: '45.5905', lon: '-122.7549')
      clark_location = FactoryBot.create(:location, region: nil, name: "Clark's Corner", lat: '45.5905', lon: '-122.7549')
      rebo_location = FactoryBot.create(:location, region: nil, name: "Rebo's Rental", lat: '45.5905', lon: '-122.7549')
      FactoryBot.create(:location_machine_xref, location: rip_location, machine: FactoryBot.create(:machine, name: 'Sass'))
      FactoryBot.create(:location_machine_xref, location: clark_location, machine: FactoryBot.create(:machine, name: 'Sass 2'))
      FactoryBot.create(:location_machine_xref, location: rebo_location, machine: FactoryBot.create(:machine, name: 'Bawb'))

      visit '/map'

      sleep 1

      page.find('#open_filter_modal_button').click
      page.find('#by_machine_select + .select2-container .select2-selection').click
      page.find('#by_machine_select + .select2-container .select2-search__field').set('Bawb')
      sleep 0.5
      page.find('.select2-results__option', text: /\ABawb\z/).click
      page.find('.filter_modal_close').click

      click_on 'location_search_button'

      sleep 1

      expect(find('#search_results')).to have_content('Rebo')
      expect(find('#search_results')).to_not have_content('Clark')
      expect(find('#search_results')).to_not have_content('Rip City')

      # simulate selecting Clark's Corner from autocomplete
      page.execute_script("$('#by_location_id').val('#{clark_location.id}'); $('#by_machine_select').val(null).trigger('change');")

      click_on 'location_search_button'

      sleep 1

      expect(find('#search_results')).to_not have_content('Rip City')
      expect(find('#search_results')).to have_content('Clark')
      expect(find('#search_results')).to_not have_content('Rebo')

      expect(page.body).to have_css('#next_link', visible: false)
    end

    it 'shows pagination if greater than 50 locations in results' do
      51.times do |index|
        FactoryBot.create(:location, id: 5678 + index, lat: '45.5905', lon: '-122.7549', name: 'Sass Barn ' + index.to_s)
      end

      visit '/map'

      sleep 1

      expect(page.body).to have_css('#next_link', visible: true)

      click_link('2')

      sleep 1

      expect(find('#search_results')).to have_content('Sass Barn 9') # because 9 comes after 50

      click_link('1')

      sleep 1

      expect(find('#search_results')).to have_content('Sass Barn 1')
    end

    it 'frames the nearest locations to a geocoded address, then shows everything in that view' do
      # 97203 geocodes to 45.6008, -122.7606. North and South are within the
      # 15 mile search radius and frame the map; Edge is ~16 miles away, just
      # outside the radius but inside the framed view.
      FactoryBot.create(:location, region: nil, name: 'North Spot', lat: 45.80, lon: -122.76)
      FactoryBot.create(:location, region: nil, name: 'South Spot', lat: 45.40, lon: -122.76)
      FactoryBot.create(:location, region: nil, name: 'Edge Spot', lat: 45.78, lon: -122.98)

      visit '/map'
      sleep 1

      fill_in('address', with: '97203')
      click_on 'location_search_button'

      expect(find('#search_results')).to have_content('Edge Spot')
      expect(find('#search_results')).to have_content('North Spot')
      expect(find('#search_results')).to have_content('South Spot')
      # Distances are still from the searched address
      expect(page).to have_css('#search_results img[alt="distance"]')
    end

    it 'fuzzy matches a location name when no autocomplete suggestion is selected, and falls through to geocode when no match' do
      FactoryBot.create(:location, region: nil, name: 'Revenge Of The Yeti', city: 'Portland', state: 'OR', lat: '45.5905', lon: '-122.7549')
      FactoryBot.create(:location, region: nil, name: 'Unrelated Spot', city: 'Portland', state: 'OR', lat: '45.5905', lon: '-122.7549')

      visit '/map'
      sleep 1

      fill_in('address', with: 'Revenge Of')
      click_on 'location_search_button'
      sleep 1

      expect(find('#search_results')).to have_content('Revenge Of The Yeti')
      expect(find('#search_results')).to_not have_content('Unrelated Spot')

      # A string that matches no location name falls through to geocode;
      # in test env geocode is skipped and nearby_locations returns nothing.
      fill_in('address', with: 'zzz_no_match_xyz')
      click_on 'location_search_button'
      sleep 1

      expect(page).to have_content('No results in the current map view.')
    end

    it 'nearby activity button should return the nearby activity' do
      @location = FactoryBot.create(:location, lat: '45.6008356', lon: '-122.760606', city: 'Portland', zip: '97203', name: "Clark's Depot")
      @distant_location = FactoryBot.create(:location, lat: '12.6008356', lon: '-12.760606', city: 'Hillsboro', zip: '97005', name: "Ripley's Hut")

      FactoryBot.create(:user_submission, created_at: '2025-01-02', location: @location, location_name: @location.name, user_name: 'ssw', machine_name: 'Sassy Madness', submission_type: UserSubmission::NEW_LMX_TYPE)
      FactoryBot.create(:user_submission, created_at: '2025-01-03', location: @distant_location, location_name: @distant_location.name, user_name: 'ssw', machine_name: 'Pizza Attack', submission_type: UserSubmission::REMOVE_MACHINE_TYPE)

      visit '/map'

      fill_in('address', with: '97203')

      click_on 'location_search_button'

      sleep 1

      expect(page).to have_content('Map activity')
    end

    it 'events button lists upcoming events within the map view' do
      @location = FactoryBot.create(:location, lat: '45.6008356', lon: '-122.760606', city: 'Portland', zip: '97203', name: "Clark's Depot")
      FactoryBot.create(:event, location: @location, name: 'Monday Strikes', start_date: Date.new(2030, 1, 7), end_date: Date.new(2030, 1, 7))
      FactoryBot.create(:event, name: 'Distant Event', start_date: Date.new(2030, 1, 7), end_date: Date.new(2030, 1, 7), ifpa_tournament_id: 1001, latitude: 12.0, longitude: -12.0)

      visit '/map'

      fill_in('address', with: '97203')

      click_on 'location_search_button'

      expect(page).to have_css('#map_events_button', visible: true)
      # Headless Chrome's screen size matches the tablet media query, which puts the map buttons under the sidebar
      page.execute_script("$('#map_events_button').click()")

      expect(find('#map_events_container')).to have_content('Monday Strikes')
      expect(find('#map_events_container')).to have_link("Clark's Depot", href: "/map?by_location_id=#{@location.id}")
      expect(page).to_not have_content('Distant Event')

      find('#map_events .close_activity').click

      expect(page).to_not have_content('Monday Strikes')
    end
  end
end
