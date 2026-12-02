module StructuredDataHelper
  SCHEMA_TYPE_BY_LOCATION_TYPE = {
    "Airport" => "Airport",
    "Amusement Park" => "AmusementPark",
    "Arcade" => "EntertainmentBusiness",
    "Bar" => "BarOrPub",
    "Bar + Arcade" => "BarOrPub",
    "Bar + Restaurant" => "BarOrPub",
    "Bowling Alley" => "BowlingAlley",
    "Brewery" => "Brewery",
    "Campground" => "Campground",
    "Casino" => "Casino",
    "Club" => "EntertainmentBusiness",
    "Family Fun Center" => "EntertainmentBusiness",
    "Game Room" => "EntertainmentBusiness",
    "Ice Cream Parlor" => "IceCreamShop",
    "Laundromat" => "DryCleaningOrLaundry",
    "Lodging" => "LodgingBusiness",
    "Mini Golf" => "SportsActivityLocation",
    "Movie Theater" => "MovieTheater",
    "Museum" => "Museum",
    "Music Venue" => "MusicVenue",
    "Pizza Parlor" => "Restaurant",
    "Pool Hall" => "EntertainmentBusiness",
    "Recreation Facility" => "SportsActivityLocation",
    "Restaurant" => "Restaurant",
    "Shop" => "Store",
    "Skating Rink" => "SportsActivityLocation"
  }.freeze

  def location_json_ld(location)
    machine_count = location.location_machine_xrefs.select(&:machine).size
    place = {
      "@type" => SCHEMA_TYPE_BY_LOCATION_TYPE.fetch(location.location_type&.name, "Place"),
      "name" => location.name,
      "url" => map_url(by_location_id: location.id, protocol: "https"),
      "address" => {
        "@type" => "PostalAddress",
        "streetAddress" => location.street,
        "addressLocality" => location.city,
        "addressRegion" => location.state,
        "postalCode" => location.zip,
        "addressCountry" => location.country
      }.compact_blank,
      "telephone" => location.phone,
      "sameAs" => location.website.to_s.match?(%r{\Ahttps?://}i) ? location.website : nil,
      "amenityFeature" => {
        "@type" => "LocationFeatureSpecification",
        "name" => "Pinball machines",
        "value" => machine_count
      }
    }
    place["geo"] = { "@type" => "GeoCoordinates", "latitude" => location.lat.to_f, "longitude" => location.lon.to_f } if location.lat && location.lon
    place["servesCuisine"] = "Pizza" if location.location_type&.name == "Pizza Parlor"

    page = {
      "@context" => "https://schema.org",
      "@type" => "WebPage",
      "url" => place["url"],
      "dateModified" => location.date_last_updated&.iso8601,
      "mainEntity" => place.compact_blank
    }.compact_blank

    # to_json escapes <, > and & so the data can't close the script tag
    tag.script(page.to_json.html_safe, type: "application/ld+json")
  end
end
