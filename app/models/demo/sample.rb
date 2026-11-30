# The sample workspace's rows (Demo): plain data, made the same way every
# time (a fixed seed) with dates around the day it is built, so the board
# and the calendar always have something to show. Every name is invented:
# the company, its customers and their contacts are made up, phone numbers
# are in the 555-0100 to 555-0199 range set aside for fiction, and email
# addresses and websites are at example.com, a domain reserved for examples.
module Demo::Sample
  SEED = 15
  COMPANY = "Kettlewren Studio".freeze

  INDUSTRIES = [ [ "Software", "blue" ], [ "Retail", "pink" ], [ "Auto", "orange" ], [ "Home services", "yellow" ],
    [ "Professional services", "purple" ], [ "Health", "green" ], [ "Hospitality", "red" ], [ "Other", "gray" ] ].freeze
  # Each stage, its color and how likely a deal in it is to close (percent).
  STAGES = [ [ "Lead", "gray", 10 ], [ "Qualified", "blue", 25 ], [ "Proposal", "purple", 50 ],
    [ "Negotiation", "orange", 75 ], [ "Won", "green", 100 ], [ "Lost", "red", 0 ] ].freeze
  PRIORITIES = [ [ "High", "red" ], [ "Normal", "blue" ], [ "Low", "gray" ] ].freeze

  # 30 customers and their industries.
  CUSTOMERS = [
    [ "Brindlewood Software", "Software" ], [ "Mossbottom Bookshop", "Retail" ], [ "Puddingstone Garage", "Auto" ],
    [ "Hazelbrook Cleaning Co.", "Home services" ], [ "Larkspur Legal", "Professional services" ], [ "Ravelstone Yoga Loft", "Health" ],
    [ "Thistledown Tea Room", "Hospitality" ], [ "Pebblecombe Pet Grooming", "Other" ], [ "Quillfeather Apps", "Software" ],
    [ "Copperkettle Bakery", "Retail" ], [ "Ashgrove Tyres", "Auto" ], [ "Tumbleweed Lawn Care", "Home services" ],
    [ "Fennimore Accounting", "Professional services" ], [ "Larkspur Dental Studio", "Health" ], [ "Marrowby Inn", "Hospitality" ],
    [ "Wobblethorpe Florist", "Retail" ], [ "Hazelbrook Analytics", "Software" ], [ "Mossbottom Motors", "Auto" ],
    [ "Brindlewood Window Cleaning", "Home services" ], [ "Ravelstone Architects", "Professional services" ],
    [ "Thistledown Physio", "Health" ], [ "Copperkettle Coffee House", "Hospitality" ], [ "Pebblecombe Records", "Retail" ],
    [ "Ashgrove Data", "Software" ], [ "Marrowby Car Wash", "Auto" ], [ "Fennimore Pest Control", "Home services" ],
    [ "Quillfeather Translation", "Professional services" ], [ "Wobblethorpe Pharmacy", "Health" ],
    [ "Tumbleweed Taqueria", "Hospitality" ], [ "Larkspur Music School", "Other" ]
  ].freeze

  FIRST = %w[Ada Bram Cora Dev Elsie Finn Greta Hal Iris Jonah Kit Lena Milo Nell Otto Pia Quin Rhea Sol Tess].freeze
  SURNAMES = %w[Okafor Lindqvist Moreau Tanaka Haddad Kowalski Ferreira Nakamura Abernathy Castillo Petrov Mbeki].freeze

  # What the studio sells: each kind of deal, its usual value, and what a
  # customer asks for.
  OFFERS = [
    [ "Website refresh", 3_000..9_000, "a new website" ], [ "Online booking setup", 1_200..3_600, "taking bookings online" ],
    [ "Point-of-sale setup", 2_000..6_000, "a new till system" ], [ "Bookkeeping retainer", 2_400..7_200, "help with the books" ],
    [ "IT support plan", 1_800..5_400, "someone to look after their computers" ], [ "Email newsletter", 600..1_800, "a monthly newsletter" ],
    [ "Inventory system", 4_000..12_000, "keeping track of stock" ], [ "Brand refresh", 1_500..4_500, "a new logo and signage" ]
  ].freeze
  NOTES = [ "Ring before noon; they are busiest after lunch.", "Wants a fixed price, not hourly.", "Send the case study from the last job like this.",
    "Decision maker is back from leave next week." ].freeze

  # The tasks a deal has at each stage: [name, days from today it is due,
  # done], spread over the days around it.
  TASKS = {
    "Lead" => [ [ "Intro call", 1, false ] ],
    "Qualified" => [ [ "Discovery call", -3, true ], [ "Write the proposal", 4, false ] ],
    "Proposal" => [ [ "Send the proposal", -5, true ], [ "Follow up on the proposal", 2, false ] ],
    "Negotiation" => [ [ "Agree the terms", 0, false ], [ "Send the contract", 6, false ] ],
    "Won" => [ [ "Send welcome pack", -2, true ], [ "Kickoff meeting", 5, false ] ],
    "Lost" => [ [ "Ask what we could do better", -1, true ] ]
  }.freeze

  module_function

  def choices(list) = list.map { |name, color| { "name" => name, "color" => color } }

  # 30 customers: { name, industry, contact, email, phone, website,
  # customer since, account owner (a member id, taken in turn from owners) }.
  def customers(today, owners:)
    random = Random.new(SEED)
    CUSTOMERS.each_with_index.map do |(name, industry), i|
      contact = "#{FIRST[i % FIRST.size]} #{SURNAMES[(i * 5) % SURNAMES.size]}"
      { "Name" => name, "Industry" => industry, "Contact" => contact, "Email" => "#{contact.downcase.tr(" ", ".")}@example.com",
        "Phone" => format("555-01%02d", i), "Website" => "https://#{name.downcase.gsub(/[^a-z]+/, "-").delete_suffix("-")}.example.com",
        "Customer since" => (today - random.rand(30..1_500)).iso8601, "Account owner" => owners[i % owners.size] }
    end
  end

  # 40 deals around today, each named for what it sells and who to: { name,
  # customer (an index into customers), stage, value, probability, expected
  # close, owner, enquiry }. Closed deals closed in the last few weeks; open
  # ones are expected to close in the next two months.
  def deals(today, customers:)
    random = Random.new(SEED + 1)
    40.times.map do |i|
      offer = OFFERS[i % OFFERS.size]
      customer = random.rand(customers.size)
      stage, _, probability = STAGES[[ 0, 0, 1, 1, 2, 2, 3, 4, 4, 5 ][i % 10]]
      close = stage.in?(%w[Won Lost]) ? today - random.rand(1..40) : today + random.rand(3..60)
      { "Name" => "#{offer[0]}, #{customers[customer]["Name"]}", "customer" => customer, "Stage" => stage,
        "Value" => random.rand(offer[1]) / 100 * 100, "Probability" => probability, "Expected close" => close.iso8601,
        "Owner" => customers[customer]["Account owner"],
        "Enquiry" => "#{customers[customer]["Contact"]} asked about #{offer[2]}." }
    end
  end

  # Each deal's tasks: { name, deal (an index into deals), due, assignee,
  # priority, done, notes }. Open tasks of a deal being negotiated are high
  # priority, a lead's low.
  def tasks(today, deals)
    deals.each_with_index.flat_map do |deal, index|
      TASKS.fetch(deal["Stage"]).map do |name, days, done|
        due = done ? today - 1 - index % 14 : today + days + index % 9 - 2
        priority = if done then "Normal" elsif deal["Stage"] == "Negotiation" then "High" elsif deal["Stage"] == "Lead" then "Low" else "Normal" end
        { "Name" => name, "deal" => index, "Due" => due.iso8601, "Assignee" => deal["Owner"], "Priority" => priority,
          "Done" => done, "Notes" => (NOTES[index / 4 % NOTES.size] if index % 4 == 0 && !done) }
      end
    end
  end
end
