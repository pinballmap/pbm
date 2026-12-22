require 'spec_helper'

describe SuggestedLocation do
  before(:each) do
    @suggested_location = FactoryBot.create(:suggested_location, id: 1000, region: FactoryBot.create(:region, name: 'chicago'), lat: 1, lon: 2, name: 'foo', street: 'foo', state: 'OR', zip: '97203', city: 'Portland', machines: 'Batman', all_ages: 'Yes', payment_type: 'Free Play')
    @user = FactoryBot.create(:user, email: 'yeah@ok.test')
  end

  describe '.street_from' do
    it 'keeps everything up to the street number' do
      {
        [ '388 Union Ave, Brooklyn, NY 11211, USA', '388' ] => '388 Union Ave',
        [ 'Via Torino, 40, 20123 Milano MI, Italy', '40' ] => 'Via Torino, 40',
        [ 'Via Roma, 12/A, 20123 Milano MI, Italy', '12/A' ] => 'Via Roma, 12/A',
        [ 'Shop 4, 123 Main St, Sydney NSW 2000, Australia', '123' ] => 'Shop 4, 123 Main St',
        [ 'P.za del Duomo, Milano MI, Italy', nil ] => 'P.za del Duomo',
        [ 'Main St, Springfield, USA', '99' ] => 'Main St'
      }.each do |(address, number), street|
        expect(SuggestedLocation.street_from(address, number)).to eq(street)
      end
    end
  end

  describe 'after_create' do
    it 'should put http:// in front of websites without one' do
      expect(@suggested_location.website).to be(nil)

      location_with_complete_website = FactoryBot.create(:suggested_location, name: 'foo', machines: 'Batman', street: '123 Eye Way', website: 'http://foo.test')
      expect(location_with_complete_website.website).to eq('http://foo.test')

      location_with_incomplete_website = FactoryBot.create(:suggested_location, name: 'foo', machines: 'Batman', street: '123 Eye Way', website: 'bar.test')
      expect(location_with_incomplete_website.website).to eq('http://bar.test')

      location_with_incomplete_website = FactoryBot.create(:suggested_location, name: 'foo', machines: 'Batman', street: '123 Eye Way', website: '')
      expect(location_with_incomplete_website.website).to be(nil)

      expect(@suggested_location.country).to eq('US')

      filled_in_country = FactoryBot.create(:suggested_location, name: 'foo', machines: 'Batman', street: '123 Eye Way', country: 'FR')
      expect(filled_in_country.country).to eq('FR')
    end

    it 'should tag the location with US as the country if no country is sent' do
      expect(@suggested_location.website).to be(nil)

      location_with_complete_website = FactoryBot.create(:suggested_location, name: 'foo', machines: 'Batman', street: '123 Eye Way', website: 'http://foo.test')
      expect(location_with_complete_website.website).to eq('http://foo.test')

      location_with_incomplete_website = FactoryBot.create(:suggested_location, name: 'foo', machines: 'Batman', street: '123 Eye Way', website: 'bar.test')
      expect(location_with_incomplete_website.website).to eq('http://bar.test')
    end

    it 'should strip starting and ending whitespace' do
      location_with_whitespace = FactoryBot.create(:suggested_location, name: ' foo ', machines: 'Batman', street: '123 Eye Way')
      expect(location_with_whitespace.name).to eq('foo')
    end

    it 'should generate admin notes if certain conditions are met' do
      location_without_type = FactoryBot.create(:suggested_location, name: 'Bar Bar The Bar', machines: 'Batman', street: '123 Eye Way', location_type_id: nil, place_id: 'abc123')
      expect(location_without_type.admin_notes).to eq('No location type, please add;')

      FactoryBot.create(:location, name: 'Nacho', street: '123 Eye Way', city: 'Garbon', zip: '90210')
      possible_duplicate_location = FactoryBot.create(:suggested_location, name: 'Nacho', street: '123 Eye Way', city: 'Garbon', zip: '90210', machines: "Batman", location_type_id: nil, place_id: 'abc123')

      expect(possible_duplicate_location.admin_notes).to eq('Possible duplicate, please check; No location type, please add;')
    end

    it 'should note when place_id is missing' do
      location_without_place_id = FactoryBot.create(:suggested_location, name: 'Bar Bar The Bar', machines: 'Batman', street: '123 Eye Way', place_id: nil)
      expect(location_without_place_id.admin_notes).to eq('Missing place_id, please add - https://developers.google.com/maps/documentation/javascript/examples/places-placeid-finder')

      location_without_type_or_place_id = FactoryBot.create(:suggested_location, name: 'Bar Bar The Bar', machines: 'Batman', street: '123 Eye Way', location_type_id: nil, place_id: nil)
      expect(location_without_type_or_place_id.admin_notes).to eq('No location type, please add; Missing place_id, please add - https://developers.google.com/maps/documentation/javascript/examples/places-placeid-finder')

      location_with_place_id = FactoryBot.create(:suggested_location, name: 'Bar Bar The Bar', machines: 'Batman', street: '123 Eye Way', place_id: 'ChIJ123')
      expect(location_with_place_id.admin_notes).to be(nil)
    end
  end

  describe 'validates all_ages' do
    it 'only allows Yes, At Times, No, or blank' do
      [ 'Yes', 'At Times', 'No', '', nil ].each do |v|
        @suggested_location.all_ages = v
        expect { @suggested_location.save! }.to_not raise_error
      end

      @suggested_location.all_ages = 'Not All Ages'
      expect { @suggested_location.save! }.to raise_error
    end
  end

  describe 'validates payment_type' do
    it 'only allows Free Play, No, or blank' do
      [ 'Free Play', 'No', '', nil ].each do |v|
        @suggested_location.payment_type = v
        expect { @suggested_location.save! }.to_not raise_error
      end

      @suggested_location.payment_type = 'Per Game'
      expect { @suggested_location.save! }.to raise_error
    end
  end

  describe 'validates presence on update' do
    it 'does not require zip' do
      @suggested_location.zip = nil
      expect { @suggested_location.save! }.to_not raise_error
    end
  end

  describe '#address_incomplete?' do
    it 'should be true based on lack of address' do
      expect(@suggested_location.address_incomplete?).to be(false)

      @suggested_location.state = nil
      expect(@suggested_location.address_incomplete?).to be(false)

      @suggested_location.zip = nil
      expect(@suggested_location.address_incomplete?).to be(false)

      @suggested_location.street = nil
      expect(@suggested_location.address_incomplete?).to be(true)
    end
  end

  describe '#convert_to_location' do
    it 'should create a rails_admin history entry' do
      @suggested_location.convert_to_location(@user.email)

      location_id = Location.last.id
      results = ActiveRecord::Base.connection.execute(<<HERE)
select event, item_type, item_id from versions order by created_at limit 1
HERE

      expect(results.values).to eq([ [ 'converted from suggested location', 'Location', location_id ] ])
    end

    it 'requires country' do
      @suggested_location.country = nil
      @suggested_location.convert_to_location(@user.email)

      expect(@suggested_location.errors.messages).to include(base: [ 'Country is a required field for conversion.' ])
    end

    it 'requires location_type' do
      @suggested_location.location_type_id = nil
      @suggested_location.convert_to_location(@user.email)

      expect(@suggested_location.errors.messages).to include(base: [ 'Location type is a required field for conversion.' ])
    end

    it 'reports all missing fields at once, not just the first' do
      @suggested_location.payment_type = nil
      @suggested_location.all_ages = nil
      @suggested_location.location_type_id = nil
      @suggested_location.convert_to_location(@user.email)

      expect(@suggested_location.errors[:base]).to contain_exactly(
        'Location type is a required field for conversion.'
      )
    end

    it 'carries all_ages and payment_type onto the created location' do
      @suggested_location.all_ages = 'Yes'
      @suggested_location.payment_type = 'Free Play'
      @suggested_location.save!

      @suggested_location.convert_to_location(@user.email)

      location = Location.last
      expect(location.all_ages).to eq('Yes')
      expect(location.payment_type).to eq('Free Play')
    end
  end
end
