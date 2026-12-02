require 'spec_helper'

describe 'location summary on the map page', type: :request do
  def doc
    Nokogiri::HTML(response.body)
  end

  def json_ld
    JSON.parse(doc.at('script[type="application/ld+json"]').text)
  end

  before do
    @location = FactoryBot.create(:location, name: 'Ground </script> Kontrol', street: '115 NW 5th Ave', city: 'Portland', state: 'OR', zip: '97209', country: 'US', lat: 45.52, lon: -122.67, location_type: FactoryBot.create(:location_type, name: 'Bar + Arcade'))
    group = FactoryBot.create(:machine_group)
    @grouped_first = FactoryBot.create(:machine, name: 'Godzilla (Premium)', machine_group: group)
    @grouped = FactoryBot.create(:machine, name: 'Godzilla (Pro)', manufacturer: 'Stern', year: 2021, machine_group: group)
    @single = FactoryBot.create(:machine, name: 'Attack from Mars')
    FactoryBot.create(:location_machine_xref, location: @location, machine: @grouped)
    FactoryBot.create(:location_machine_xref, location: @location, machine: @single)
  end

  it 'renders the location and its machines into the initial HTML' do
    get '/map', params: { by_location_id: @location.id }

    summary = doc.at('#location_summary')
    expect(summary.at('h1').text).to eq('Ground </script> Kontrol')
    expect(summary.text).to include('115 NW 5th Ave, Portland, OR 97209')
    expect(summary.css('.summary_machine_link').map(&:text)).to eq([ 'Attack from Mars', 'Godzilla (Pro)' ])
    expect(summary.css('.summary_machine_link').map { |a| a['href'] }).to eq([ "/map?by_machine_id=#{@single.id}", "/map?by_machine_id=#{@grouped_first.id}" ])
    expect(summary.at('.permalink')['href']).to eq("/map?by_location_id=#{@location.id}")
  end

  it 'adds LocalBusiness structured data that cannot break out of its script tag' do
    get '/map', params: { by_location_id: @location.id }

    expect(response.body).not_to include('Ground </script>')
    expect(doc.at('#locations script[type="application/ld+json"]')).to be_nil
    place = json_ld['mainEntity']
    expect(place['@type']).to eq('BarOrPub')
    expect(place['name']).to eq('Ground </script> Kontrol')
    expect(place['url']).to eq("https://www.example.com/map?by_location_id=#{@location.id}")
    expect(place['address']).to include('addressLocality' => 'Portland', 'addressCountry' => 'US')
    expect(place['amenityFeature']['value']).to eq(2)
  end

  it 'lists upcoming events' do
    FactoryBot.create(:event, location: @location, name: 'Monday Knockout', start_date: Date.current + 3)
    get '/map', params: { by_location_id: @location.id }

    expect(doc.at('#location_summary').text).to include('Monday Knockout')
  end

  it 'is skipped for multiple or unknown locations' do
    get '/map', params: { by_location_id: [ @location.id, @location.id + 1 ] }
    expect(doc.at('#location_summary')).to be_nil

    get '/map', params: { by_location_id: 0 }
    expect(doc.at('#location_summary')).to be_nil
    expect(doc.at('script[type="application/ld+json"]')).to be_nil
  end
end
