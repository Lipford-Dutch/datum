# The sample workspace's Welcome page (Demo): what the workspace is, in
# plain words, and where to look first, around an embedded view of the open
# jobs.
module Demo::Welcome
  module_function

  def html(embed)
    <<~HTML
      <p>This is a small, made-up business that does repairs and building jobs for its customers. Everything here is sample data: the people, the addresses and the phone numbers are invented. Change anything you like, or remove it all in one step when you are done looking.</p>
      <h2>What is here</h2>
      <ul>
        <li><strong>Customers</strong>: who the work is for. Each customer shows its jobs, and <em>Job total</em> adds up their prices.</li>
        <li><strong>Jobs</strong>: the work itself. A job links to its customer and shows the customer's phone, adds up what its materials cost, and works out its margin: the price less the material cost.</li>
        <li><strong>Tasks</strong>: the steps of each job, ticked off as they are done.</li>
        <li><strong>Materials</strong>: what each job uses. Cost is the quantity times the cost of one.</li>
      </ul>
      <h2>Try this</h2>
      <ul>
        <li>Open <strong>Jobs</strong> and switch to <em>Jobs by status</em>, a board: drag a card to another column to change its status.</li>
        <li>Switch to <em>Calendar</em> to see when each job starts and finishes, and drag a job to another day.</li>
        <li>Change a material's quantity and watch its job's material cost and margin follow.</li>
        <li><em>Job request</em> is a form that adds a job. Switch on its public link to let customers send requests without an account.</li>
        <li>Mark a job <em>Done</em>: the rule <em>Tell the owner when a job is done</em> puts a notification under the bell. Jobs → Rules shows it.</li>
      </ul>
      <h2>Open jobs</h2>
      #{embed}
      <p>When you are ready to start on your own, an owner removes the sample workspace with the button at the top of this page, or from the members page under Workspace. That deletes what the sample made. Anything you added is named first: pages you put under this one are kept and moved to the top level, and rows you added to its tables, or links to it from your own tables, are deleted only if you tick them.</p>
    HTML
  end
end
