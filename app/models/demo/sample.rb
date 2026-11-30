# The sample workspace's rows (Demo): plain data, made the same way every
# time (a fixed seed) with dates around the day it is built, so the board
# and the calendar always have something to show. Every name is invented:
# made-up surnames, streets in the town of Sampleton, phone numbers in the
# 555-0100 to 555-0199 range set aside for fiction, and email addresses at
# example.com, a domain reserved for examples.
module Demo::Sample
  SEED = 15

  FIRST = %w[Ada Bram Cora Dev Elsie Finn Greta Hal Iris Jonah Kit Lena Milo Nell Otto Pia Quin Rhea Sol Tess].freeze
  SURNAMES = %w[Quillfeather Bramblewick Thistledown Marrowby Fennimore Copperkettle Ashgrove Puddingstone Larkspur
    Wobblethorpe Hazelbrook Tumbleweed Brindlewood Mossbottom Pebblecombe Ravelstone].freeze
  BUSINESSES = [ "Thistledown Tea Room", "Copperkettle Bakery", "Larkspur Dental Studio", "Puddingstone Bike Repair",
    "Hazelbrook Day Nursery", "Mossbottom Bookshop", "Ravelstone Yoga Loft", "Pebblecombe Pet Grooming" ].freeze
  STREETS = [ "Placeholder Lane", "Example Avenue", "Sample Street", "Fictional Way", "Pretend Road", "Imaginary Court",
    "Makebelieve Drive", "Specimen Row" ].freeze

  # Each kind of job: its price range, the materials it takes (name, how
  # many, cost each) and its tasks.
  KINDS = [
    [ "Deck repair", 1_800..4_200, [ [ "Pressure-treated boards", 20..60, 14.50 ], [ "Deck screws, box of 350", 2..5, 32.00 ], [ "Joist hangers", 10..30, 3.25 ] ],
      [ "Site visit and measure", "Replace rotten boards", "Seal and clean up" ] ],
    [ "Kitchen backsplash", 900..2_400, [ [ "Ceramic tile, box", 4..12, 48.00 ], [ "Thinset mortar, bag", 2..4, 22.50 ], [ "Grout, bag", 1..3, 18.75 ] ],
      [ "Choose the tile", "Tile the wall", "Grout and seal" ] ],
    [ "Fence install", 2_500..6_500, [ [ "Cedar pickets", 80..200, 4.80 ], [ "Fence posts", 10..30, 21.00 ], [ "Concrete mix, bag", 10..30, 6.25 ] ],
      [ "Mark the line", "Set the posts", "Hang the pickets" ] ],
    [ "Bathroom refresh", 3_000..8_000, [ [ "Vanity unit", 1..1, 640.00 ], [ "Floor tile, box", 6..14, 52.00 ], [ "Paint, gallon", 2..3, 38.00 ] ],
      [ "Strip out", "Fit the vanity", "Tile the floor", "Paint" ] ],
    [ "Gutter cleaning", 250..600, [ [ "Gutter sealant, tube", 1..4, 9.50 ] ],
      [ "Clear the gutters", "Flush the downspouts" ] ],
    [ "Interior painting", 1_200..3_600, [ [ "Paint, gallon", 4..12, 38.00 ], [ "Rollers and trays", 1..3, 24.00 ], [ "Drop cloths", 2..4, 11.00 ] ],
      [ "Move the furniture", "Prime", "Two coats" ] ],
    [ "Shed build", 4_000..9_000, [ [ "Framing lumber", 40..90, 7.25 ], [ "Roof shingles, bundle", 6..12, 36.00 ], [ "Shed door kit", 1..1, 210.00 ] ],
      [ "Level the base", "Frame the walls", "Roof it", "Hang the door" ] ],
    [ "Window replacement", 1_500..5_500, [ [ "Vinyl window", 1..6, 385.00 ], [ "Window trim, length", 4..16, 12.00 ], [ "Caulk, tube", 2..6, 7.50 ] ],
      [ "Measure the openings", "Order the windows", "Fit and trim" ] ]
  ].freeze

  STATUSES = [ "Requested", "Scheduled", "In progress", "Done" ].freeze

  module_function

  # 30 customers: { name, phone, email, address }.
  def customers
    random = Random.new(SEED)
    people = 22.times.map { |i| "#{FIRST[i % FIRST.size]} #{SURNAMES[(i * 7) % SURNAMES.size]}" }.uniq
    (people + BUSINESSES).each_with_index.map do |name, i|
      { "Name" => name, "Phone" => format("555-01%02d", i), "Email" => "#{name.downcase.gsub(/[^a-z]+/, ".")}@example.com",
        "Address" => "#{random.rand(2..240)} #{STREETS[i % STREETS.size]}, Sampleton" }
    end
  end

  # 40 jobs around today, each named for its kind and customer: { name,
  # customer (an index into customers),
  # status, start, finish, price, kind (an index into KINDS) }. Past jobs
  # are done, ones under way are in progress, later ones scheduled, and a
  # few new ones requested with no dates yet.
  def jobs(today, customers:)
    random = Random.new(SEED + 1)
    40.times.map do |i|
      kind = KINDS[i % KINDS.size]
      customer = random.rand(customers.size)
      start = today + random.rand(-30..40)
      finish = start + random.rand(0..6)
      status = if i % 10 == 9 then "Requested"
      elsif finish < today then "Done"
      elsif start <= today then "In progress"
      else "Scheduled"
      end
      dated = status != "Requested"
      { "Name" => "#{kind[0]}, #{customers[customer]["Name"]}", "customer" => customer, "Status" => status, "Start" => (start.iso8601 if dated),
        "Finish" => (finish.iso8601 if dated), "Price" => (random.rand(kind[1]) / 50 * 50), "kind" => i % KINDS.size }
    end
  end

  # Each job's materials: { name, job (an index into jobs), qty, unit cost }.
  def materials(jobs)
    random = Random.new(SEED + 2)
    jobs.each_with_index.flat_map do |job, index|
      KINDS[job["kind"]][2].map do |name, quantity, cost|
        { "Name" => name, "job" => index, "Qty" => random.rand(quantity), "Unit cost" => cost }
      end
    end
  end

  # Each job's tasks: { name, job, done, due }. A done job's tasks are all
  # done; one under way has its first done.
  def tasks(jobs)
    jobs.each_with_index.flat_map do |job, index|
      steps = KINDS[job["kind"]][3]
      steps.each_with_index.map do |name, step|
        done = job["Status"] == "Done" || (job["Status"] == "In progress" && step.zero?)
        due = (Date.iso8601(job["Start"]) + step).iso8601 if job["Start"]
        { "Name" => name, "job" => index, "Done" => done, "Due" => due }
      end
    end
  end
end
