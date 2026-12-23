desc "One-time fix: resets locations.machine_count to the number of current location_machine_xrefs, where it differs"
task recount_location_machines: :environment do
  fixed = ActiveRecord::Base.connection.update(<<~SQL)
    UPDATE locations
    SET machine_count = counts.cnt
    FROM (
      SELECT l.id AS location_id, COUNT(lmx.id) AS cnt
      FROM locations l
      LEFT JOIN location_machine_xrefs lmx
        ON lmx.location_id = l.id AND lmx.deleted_at IS NULL
      GROUP BY l.id
    ) counts
    WHERE locations.id = counts.location_id
      AND locations.machine_count <> counts.cnt
  SQL

  puts "Corrected machine_count on #{fixed} locations"
end
