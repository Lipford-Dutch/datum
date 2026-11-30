# The sample workspace's Welcome page (Demo): what the workspace is, in
# plain words, and where to look first, around the deals board and the open
# tasks, embedded.
module Demo::Welcome
  module_function

  # pipeline, tasks: the embedded views, as attachment tags.
  def html(pipeline:, tasks:)
    <<~HTML
      <p>This is the hub of #{Demo::Sample::COMPANY}, a small, made-up firm that sets up websites, booking and bookkeeping for other small businesses. Everything here is sample data: the companies, the people, the phone numbers and the email addresses are invented. Change anything you like, or remove it all in one step when you are done looking.</p>
      <h2>What is here</h2>
      <ul>
        <li><strong>Customers</strong>: the businesses the studio works for, from software firms to a tea room. Each shows its deals, <em>Won value</em> adds up the deals it has won and <em>Open deals</em> counts the ones still in play.</li>
        <li><strong>Deals</strong>: the work being sold. A deal links to its customer, looks up the customer's industry, and works out its <em>Weighted value</em>: the value times the probability of winning it.</li>
        <li><strong>Tasks</strong>: the next steps on each deal, with a due date and who does it, ticked off as they are done. Each deal counts its open tasks.</li>
      </ul>
      <h2>Try this</h2>
      <ul>
        <li>Open <strong>Deals</strong>: it opens on <em>Pipeline</em>, a board with a column for each stage. Drag a deal to another stage. Move one to <em>Won</em>: the rule <em>Tell the owner when a deal is won</em> puts a notification under the bell of the deal's owner. Deals → Rules shows it.</li>
        <li>Open <strong>Tasks</strong> and switch to <em>Calendar</em> to see what is due when, and drag a task to another day. <em>Open tasks</em> lists what is left, soonest first.</li>
        <li>Open <strong>Customers</strong> and switch to <em>By industry</em> to see them grouped.</li>
        <li><em>New lead</em> is a form on Deals. Switch on its public link to let anyone send an enquiry without an account; the rule <em>Enquiries start as leads</em> puts each one at the stage Lead.</li>
        <li>Change a deal's value or probability and watch its weighted value, and its customer's totals, follow.</li>
      </ul>
      <h2>Pipeline</h2>
      #{pipeline}
      <h2>What is due</h2>
      #{tasks}
      <p>When you are ready to start on your own, an owner removes the sample workspace with the button at the top of this page, or from the members page under Workspace. That deletes what the sample made. Anything you added is named first: pages you put under this one are kept and moved to the top level, and rows you added to its tables, or links to it from your own tables, are deleted only if you tick them.</p>
    HTML
  end
end
