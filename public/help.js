// Student Babysitters. The questions under /help, and how one typed there or
// on the contact page is matched to them. That is done in the browser, so what
// someone types while looking is never sent anywhere.
//
// Each question has a page of its own, /help/<id>, which app.js shows and
// functions/_help.js writes into the answer to the first request, so a
// search engine reads the same page. page() makes it for both.
//
// To add a question, add a line to a group: an id made of the question's words
// that never changes, since links and search engines have it, the question, the
// answer, other words a parent may use for it, and the steps to it on the site.
//
// An answer is written for a parent who does not use the site yet, as Evan
// writes: it answers in the first sentence, then says how the site works around
// that, as we and you. A line break starts a paragraph. It has no links, which go
// in the steps under it. A step names each button as the site does, in **two stars**,
// and a page as [Bookings](/bookings), which a guest is taken to in the demo.

(() => {
"use strict";

const GROUPS = [
  // The two sides have a photo, and are what /help shows, with their first questions. The rest are found by searching.
  // also is questions of another group that belong in it too.
  { id: "find-a-babysitter", name: "I need a babysitter", photo: "/help-parent.jpg", items: [
    ["who-are-the-babysitters", "Who are the babysitters?",
      "The babysitters are students in 6th through 12th grade who live near you. Their parents list them on Student Babysitters and answer every request, so you'll always be making plans with another parent.\nEvery student is a little different. Some watch kids on their own, some help out while you're home (we call that a Mother's Helper), and some bring a parent along. For each student, you'll see their grade, how much they charge per hour, the ages of the children they're comfortable watching and any training they've had (e.g. CPR), so you can choose someone who is a good fit for your family.",
      "age old teenager teen young grade", [
        "Open [Find a sitter](/sitters).",
        "Select **Babysitter** or **Mother's Helper** to see only that kind, or **Filters** to choose a minimum grade, price or training.",
        "Select a student to see their page."]],
    ["how-do-i-book-a-babysitter", "How do I book a babysitter?",
      "You tell us where you need a babysitter, the date and time, and how many children they would be watching. We'll show you students who live nearby, along with the total price for the hours you need. When you find someone you like, you open their page and send a request to book them.\nYour request goes to the student's parent, who can accept or decline it, and we'll email you as soon as they answer. Nothing is booked until they accept. Student Babysitters is parent to parent, so you'll write a short message with your request, and the two of you can talk it through from there.",
      "hire request reserve find search schedule get sitter need", [
        "Open [Find a sitter](/sitters).",
        "Choose **Where**, **When** and **Who**, and then select **Search**.",
        "Select a student you like.",
        "Check the date, time and kids, and then select **Request**.",
        "Write a message to their parent and select **Send request**.",
        "Watch for the answer in your email, or in [Bookings](/bookings)."]],
    ["what-is-a-mothers-helper", "What is a Mother's Helper?",
      "A Mother's Helper is a student who plays with your kids while you or another adult is home. It's a nice way to get some work done or make dinner, and it lets a younger student get experience before babysitting on their own.\nOn Student Babysitters, each student's parents choose whether their student babysits on their own, is a Mother's Helper, or comes with a parent. When you search for a babysitter, you can choose to see only the students who are Mother's Helpers.",
      "mothers helper adult home younger", [
        "Open [Find a sitter](/sitters).",
        "Select **Mother's Helper** above the results.",
        "Select a student to see the ages they help with and the longest they can stay."]],
    ["can-the-students-parent-come-along", "Can the student's parent come along?",
      "Yes, and we think it's a great way for two families to meet. Some students always babysit with a parent there, and you'll see them listed as Student + Parent.\nThe first time you book a student, we ask their parent whether they'd like to come along before they accept your request, and we'll tell you what they decided so you know who to expect.",
      "mom dad stay accompany supervise go too", [
        "Open [Find a sitter](/sitters).",
        "Look for **Student + Parent** under a student's name.",
        "After you book, open the booking in [Bookings](/bookings). **Comes along** tells you what their parent decided."]],
    ["why-can-i-not-see-a-students-name-or-calendar", "Why can I not see a student's name or calendar?",
      "We keep most of a student's page private until there's a connection between your two families. You can still see what grade they're in, how much they charge per hour, the ages of the children they're comfortable watching, any training they've had and about how far away they live. If they sound like a good fit, you can send their parent a request.\nYou'll see the rest of the page (e.g. their first name, the schools they go to, the dates they're available and their referrals) once their parent accepts your request. You'll also see it if you know their family, or if you both know the same family. That's why we ask which parents you know when you join.",
      "hidden locked missing details profile blank limited", [
        "Open [Parents](/parents).",
        "Select **Know them?** next to each parent you know.",
        "Go back to [Find a sitter](/sitters). You'll see more about the students in families you know, or that they know."]],
    ["how-do-i-pay-the-babysitter", "How do I pay the babysitter?",
      "You pay the student directly, in whatever way works for you and their parent (e.g. cash or Venmo). Student Babysitters doesn't handle payments, and we don't take any part of what the student earns.\nYou'll see the total price before you send a request, so you'll know how much to pay the student at the end of the booking.",
      "payment cash venmo zelle money tip credit card", [
        "Open [Bookings](/bookings).",
        "Select a booking.",
        "Look for **Price** under **Details**. That's the total to pay the student."]],
    ["how-is-the-price-worked-out", "How is the price worked out?",
      "Each student's family decides how much the student charges per hour, and some charge a little more per hour for each additional child. When you search on Student Babysitters, we do the math for you and show the total price for the hours you need and the number of children you have.\nYou'll see that total before you send your request, and it won't change if the family decides to charge a different price later. We don't add any fees.",
      "rate hourly much charge total additional kid", [
        "Open [Find a sitter](/sitters).",
        "Choose **When** with a start and end time, and **Who** with the ages of your kids.",
        "Select **Search**. The price next to each student is the total for that time."]],
    ["can-i-book-more-than-one-date", "Can I book more than one date?",
      "Yes, you can book the same student as often as you'd like. Each request on Student Babysitters is for one date, so if you need help on a few different days, you would send a request for each one. That way their parent can accept the days their student is available, even if one of the other days doesn't work.\nWe don't have repeating bookings yet (e.g. every Tuesday), but once you've found a student your kids love, it only takes a moment to ask again.",
      "multiple dates repeat weekly recurring every week regular", [
        "Open [Find a sitter](/sitters) and select the student.",
        "Choose the first date and select **Request**.",
        "Go back to their page and send a request for each of the other dates.",
        "See all of them on the calendar in [Bookings](/bookings)."]],
    ["how-do-i-tell-the-sitter-about-allergies-wifi-and-bedtime", "How do I tell the sitter about allergies, wifi and bedtime?",
      "You write it down once and we take care of sharing it. Student Babysitters has a page called House info for the things a babysitter needs to know, like allergies, the wifi password, bedtime and who to call in an emergency.\nThe student's parent can see your House info from the time they accept your request until the day after the booking, so they can go over it with their student beforehand. Other parents can't see it, and you won't have to write it all out again the next time you book a babysitter.",
      "emergency contacts medicine instructions food password house notes", [
        "Open [House info](/house).",
        "Fill in what a babysitter should know, such as **Emergency contacts** and **Allergies and medicines**. You can leave the rest empty.",
        "Select **Save**."]],
    ["when-do-i-get-the-other-parents-phone-number", "When do I get the other parent's phone number?",
      "You'll each see the other parent's phone number as soon as a booking is accepted. That way you can call or text to talk about the details, and you can reach each other while the student is babysitting.\nUntil then, you can write to each other about the request on Student Babysitters. We don't show anyone's phone number before there's a booking.",
      "call text contact number reach", [
        "Open [Bookings](/bookings).",
        "Select a booking that was accepted.",
        "Look for **Phone** under **Details**."]],
    ["how-do-i-change-the-date-or-time-of-a-booking", "How do I change the date or time of a booking?",
      "Plans change, so either parent can open the booking and ask for a different date or time. If the booking was already accepted, the other parent needs to agree to the new date or time.\nWe'll email them right away, and we'll show both of you the deadline for their answer. If they don't agree to the change by the deadline, the booking is canceled, so nobody is left wondering whether the student is still coming.",
      "reschedule move edit different day later earlier", [
        "Open [Bookings](/bookings) and select the booking.",
        "Select **Change**.",
        "Choose the new date, start and end.",
        "Select the button at the bottom to ask the other parent."]],
    ["how-do-i-cancel-a-booking", "How do I cancel a booking?",
      "Either parent can open the booking and cancel it, at any time until the babysitting is over, and we'll email the other parent right away. There's no fee, but please let them know as early as you can, since a student may have turned down other plans.\nStudent Babysitters is built on families counting on each other, so once a family has had 5 bookings, other parents can see what percentage of those bookings were completed instead of canceled.",
      "cancellation call off sick emergency refund penalty", [
        "Open [Bookings](/bookings) and select the booking.",
        "Select **Cancel**.",
        "Confirm that you want to cancel it. We'll email the other parent."]],
    ["a-parent-has-not-answered-my-request", "A parent has not answered my request",
      "Every request on Student Babysitters goes to the student's parent, and we email them as soon as you send it. Some parents answer quickly and others need a day to check with their student, so sending them a friendly message is a good first step.\nYou're also welcome to ask another student while you wait. If the parent hasn't answered by the date you needed a babysitter, your request expires on its own and you don't need to cancel it.",
      "waiting pending reply respond ignored no response", [
        "Open [Bookings](/bookings) and select the request.",
        "Select **Message** to write to the parent.",
        "To ask someone else too, open [Find a sitter](/sitters) and choose another student."]],
    ["the-sitter-did-not-come", "The sitter did not come",
      "Please call or text the student's parent first. You'll have their phone number on the booking once it's accepted, and since parents arrange everything on Student Babysitters, they're the best person to tell you what happened.\nIf you can't reach them, or something doesn't feel right, open the booking and report a concern to us so we can look into it. We don't tell the other parent who reported it.",
      "no show late never arrived missing did not show up", [
        "Open [Bookings](/bookings) and select the booking.",
        "Call or text the number next to **Phone**.",
        "If you can't reach them, select **Report a concern** at the bottom, tell us what happened and select **Send report**."]],
  ] },
  { id: "my-student-babysits", name: "My student babysits", photo: "/help-student.jpg", also: ["how-do-i-change-the-date-or-time-of-a-booking", "how-do-i-cancel-a-booking", "when-do-i-get-the-other-parents-phone-number", "who-sees-my-home-address"], items: [
    ["how-do-i-list-my-student", "How do I list my student?",
      "You create the account as the parent, and then add a page for your student. You choose the ages of the children they're comfortable watching, how much they charge per hour, how far from home they can babysit, and the days and times they're available. You can also write a little about your student so other parents get to know them. If you run out of time, you can save what you have and finish the page later.\nYour student doesn't need an account. When another parent would like to book your student, the request comes to you, and nothing is booked until you accept it.",
      "add child kid daughter son post create profile page babysitter become work sign up", [
        "Open [My students](/family).",
        "Select **Add a student**.",
        "Go through the steps, from the kind of babysitter they are to who can see their page.",
        "On the last step, select **Publish**."]],
    ["my-student-babysits-what-do-the-parents-do", "My student babysits. What do the parents do?",
      "The parents do everything except the babysitting! You create your student's page, answer requests, talk with the other parent and decide which bookings to accept. All communication on Student Babysitters is parent to parent.\nYou can also go along with your student when they babysit. The first time a family books your student, we'll ask whether you plan to go along before you accept. We recommend it, especially if you don't know the family.",
      "responsible role parent manage message teen own account themselves", [
        "Open [Bookings](/bookings).",
        "Select a request for your student that says **Waiting**.",
        "Read the message and the details, and select **Message** if you have a question.",
        "Select **Accept** or **Decline**."]],
    ["what-age-or-grade-does-a-student-have-to-be", "What age or grade does a student have to be?",
      "Students can be listed on Student Babysitters from 6th through 12th grade. You know your student best, so it's up to you to decide when they're ready to babysit, and whether they're ready to do it on their own.\nA younger student can start as a Mother's Helper, where a parent or another adult from the other family is home the whole time, or you can go along with them. You also choose the ages of the children they're comfortable watching (e.g. only children who are 5 or older). It's a good idea to check whether your state has its own rules about babysitting age.",
      "minimum age start young too young 5th 7th 8th grade fifth 11 12 13 eleven twelve limit ready alone year old", [
        "Open [My students](/family) and select **Edit** next to your student.",
        "Select **Kind of sitter** to choose if they babysit on their own, help while a parent is home, or come with you.",
        "Select **Ages** to choose the ages they're comfortable watching.",
        "Select **Save**."]],
    ["how-much-should-we-charge", "How much should we charge?",
      "That's up to you and your student. When you set up your student's page, you'll choose how much they charge per hour, and you can charge a little more for each additional child they watch. Other parents see the total price before they send you a request, so you won't need to have an awkward conversation about money.\nPrices vary quite a bit by neighborhood, so take a look at what other students nearby charge and think about your student's age and experience. You can change the price at any time. If a parent already sent you a request, that booking stays at the price they saw when they sent it.",
      "set price rate hourly set going rate", [
        "Open [Find a sitter](/sitters) to see what other students near you charge.",
        "Open [My students](/family) and select **Edit** next to your student.",
        "Select **Price**.",
        "Enter the **Price per hour**, and what each additional kid adds.",
        "Select **Save**."]],
    ["what-do-other-parents-see-about-a-student", "What do other parents see about a student?",
      "It depends on whether your two families are connected. If you know the other parent, or you both know the same family, they can see your student's first name, the schools they go to, the dates they're available, their referrals and what you wrote about them.\nIf you don't know each other or any of the same families, they see much less. They can see what grade your student is in, how much they charge per hour, the ages of the children they're comfortable watching, any training they've had and about how far away you live. They'll see your name if you reply to them, and your student's name only if you accept their request. We never show other parents a photo of your student or your home address, no matter how well you know each other.",
      "privacy private visible picture photo last name address", [
        "Open [Find a sitter](/sitters).",
        "Select a student in a family you know, to see a full page.",
        "Select a student with a grade in place of a name, to see the short version.",
        "Read the [Privacy Policy](/privacy) for the full list of who sees what."]],
    ["can-i-choose-who-sees-my-students-page", "Can I choose who sees my student's page?",
      "Yes. When you set up your student's page, you choose who can find it. It can be every family nearby, only families at the schools or groups you belong to, or only families you know. You can change your mind at any time.\nEven if you choose every family nearby, a parent who doesn't know you or any of the families you know will only see a short version of the page, without your student's name on it.",
      "limit restrict hide visibility only friends private", [
        "Open [My students](/family) and select **Edit** next to your student.",
        "Select **Who sees it**.",
        "Choose **Every family nearby**, **Families at our schools or groups** or **Only families we know**.",
        "Select **Save**."]],
    ["how-do-i-set-when-my-student-is-free", "How do I set when my student is free?",
      "You start with the days and times your student can usually babysit each week (e.g. Tuesdays after school and Saturday evenings). If a certain date is different, like a vacation or the night before a big test, you can change the hours for just that date or mark your student as not available.\nOther parents search for a babysitter by date and time, so if you keep this up to date, most of the requests you get will be for times your student is available. You still decide whether to accept each one.",
      "calendar availability hours schedule vacation busy", [
        "Open [My students](/family) and select **Availability** next to your student.",
        "Select **Usual hours**, choose the days and times for a usual week, and select **Save**.",
        "To change certain dates, go back to **Availability** and select them on the calendar.",
        "Choose **Not free** or **Other hours**, and select **Save**."]],
    ["how-do-i-share-my-students-page", "How do I share my student's page?",
      "Every student's page on Student Babysitters has its own link that you can send to neighbors, friends or your class chat. Anyone who opens the link can create an account without going on the waitlist and send you a request to book your student, so it's an easy way for your student to get their first few bookings.\nYou still decide whether to accept each request. If you pause your student's page, the link stops working until you unpause it.",
      "link send friends neighbors promote advertise", [
        "Open [My students](/family).",
        "Select **Share link** next to your student.",
        "Select **Copy link**, and then paste it in a text or an email."]],
    ["how-do-i-pause-or-remove-my-students-page", "How do I pause or remove my student's page?",
      "You can pause your student's page whenever they need a break from babysitting, like during exams or a sports season. Other parents won't be able to find the page while it's paused, and everything you wrote will still be there when you unpause it.\nYou can also remove the page completely if your student is done with babysitting. Removing a page can't be undone, so if you're not sure, we'd suggest pausing it instead.",
      "stop take down break delete hide temporarily", [
        "Open [My students](/family) and select **Edit** next to your student.",
        "To take a break, select the button that says **Pause**. Select **Resume** in the same place when they're ready.",
        "To take the page down for good, select **Remove**."]],
    ["how-do-referrals-work", "How do referrals work?",
      "A referral is a short note from a parent who knows your student, and it's one of the best ways to help another family feel comfortable. It shows on your student's page with the name of the parent who wrote it.\nAfter your student babysits for a family, that parent can write a referral for them. If your student is just getting started, you can also ask a parent who already knows them (e.g. a neighbor they've babysat for) to write their first referral.\nReferrals work the other way too. After your student babysits for a family, you can write a referral for that family on the booking. Only the family and the parents of babysitters they send a request to can read it, and it shows your name. Please leave kids' names out of a referral for a family, and your own kids' names out of a referral for a student, since whoever reads it may not know you.",
      "review reference recommendation rating feedback testimonial", [
        "Open [My students](/family) and select your student's name to see their page.",
        "Select **Ask for a referral** under **Referrals**.",
        "Choose parents you know, or enter a name and an email address.",
        "Select **Ask**."]],
  ] },
  { id: "joining", name: "Joining", items: [
    ["who-can-join", "Who can join?",
      "Student Babysitters is for parents and other adults who are 18 or older. You can join to find a babysitter, to list a student who babysits, or both. Students don't have accounts of their own.\nWe're letting families in by invitation for now, so we can start with small groups of parents who know each other. If a parent invites you, you can join right away. If not, just tell us your name, your email address and your ZIP code, and we'll email you when your spot is ready.",
      "sign up register create account invite invitation get access eligible", [
        "Open [Join the waitlist](/join).",
        "Enter your name, email address and ZIP code.",
        "Choose if you want to find a babysitter, help your student babysit, or both.",
        "Check the box and select **Request to join**."]],
    ["how-long-is-the-waitlist", "How long is the waitlist?",
      "We wish we could give you a date, but it depends on where you are. We're letting families in a few at a time, often one neighborhood at a time, because Student Babysitters works best when you already know some of the other parents.\nWe'll email you as soon as your spot is ready. If you know a parent who already uses Student Babysitters, you can ask them to invite you, and then you won't have to wait.",
      "waiting list when approved approval still not heard back", [
        "Open [Join the waitlist](/join).",
        "Fill in the form and select **Request to join**.",
        "Watch your email. We'll write to you as soon as your spot is ready."]],
    ["my-spot-was-ready-but-i-cannot-sign-in", "My spot was ready, but I cannot sign in",
      "We save your spot for 14 days after we email you that it's ready, and then we offer it to the next family. If it's been longer than 14 days, we've put you back on the waitlist, and we'll email you again when another spot is ready.\nIf it hasn't been 14 days, make sure you're using the same email address you gave us when you asked to join. If that doesn't work, let us know and we'll help.",
      "expired link does not work missed deadline waitlist", [
        "Open [Log in](/login).",
        "Enter the email address you used when you asked to join, and select **Continue**.",
        "Click the link in the email, or type in the code."]],
    ["how-do-i-log-in", "How do I log in?",
      "You don't need a password. Enter the email address you joined with, and we'll send you an email with a link and a code. You can click the link or type in the code, whichever is easier for you.\nIf you use Gmail or a Google account from work or school, you can select Continue with Google instead and skip the email. Just choose the same email address you joined with.\nIf you don't have an account yet, you'll need an invitation from another parent or a spot from our waitlist first. To ask for a spot, you only need to give us your name, your email address and your ZIP code.",
      "sign in password forgot reset login code google gmail", [
        "Open [Log in](/login).",
        "Enter your email address and select **Continue**.",
        "Click the link in the email, or type in the code and select **Sign in**."]],
    ["i-did-not-get-the-email-with-my-code", "I did not get the email with my code",
      "The email usually arrives within a minute or so. If you don't see it, check your spam folder and make sure you typed the same address you joined with. You can ask us to send another email, but only the code in the newest one will work.\nIf you haven't joined Student Babysitters yet, that's probably why the email didn't come. To protect everyone's privacy, the page doesn't tell you whether an email address has an account. Ask to join and we'll email you when your spot is ready.",
      "sign in log in code missing never arrived not receiving", [
        "Check your spam folder.",
        "Open [Log in](/login).",
        "Enter the email address you joined with, and select **Continue** to get a new code."]],
    ["what-does-student-babysitters-cost", "What does Student Babysitters cost?",
      "Student Babysitters is free to use, both for parents who need a babysitter and for families whose student babysits. The only thing you pay for is the student's time when they babysit for you.\nYou pay the student directly, and we don't charge a fee or take any part of what they earn.",
      "price fee free charge subscription membership money commission", [
        "Open [Find a sitter](/sitters).",
        "Choose when you need a babysitter and select **Search**.",
        "Look at the price next to each student. That's all you would pay, and you pay it to them."]],
  ] },
  { id: "safety", name: "Safety and privacy", items: [
    ["are-babysitters-or-parents-background-checked", "Are babysitters or parents background checked?",
      "No, we don't do background checks on students or parents. Instead, Student Babysitters helps you find students through parents you already know. You can see which of the parents you know also know the student's family, how many times the student has babysat through the site, and referrals with the name of the parent who wrote each one.\nNone of that takes the place of your own judgment. We recommend talking with the other parent before the first booking, meeting the student, and either asking their parent to come along or staying home yourself the first time.",
      "vetted verified screened safe safety criminal trust identity", [
        "Open [Find a sitter](/sitters) and select a student.",
        "Look for the parents you both know, next to the name of the student's parent.",
        "Scroll to **Referrals** to read what other parents wrote.",
        "Select the button to message their parent and ask anything you'd like."]],
    ["how-do-i-report-a-concern", "How do I report a concern?",
      "If a child is in danger, call 911 first.\nThen please tell us. There's a link to report a concern on every booking, every student's page and every parent's page, and we read every report. We don't tell the other parent who reported it. You don't need an account to reach us either, and you can always write to us on our contact page.",
      "complain complaint unsafe inappropriate abuse problem worried", [
        "Open [Contact us](/contact).",
        "Choose **A safety concern**.",
        "Tell us what happened and select **Send my question**."]],
    ["how-do-i-block-a-parent", "How do I block a parent?",
      "Open that parent's page and choose Block. You won't be able to message each other or see each other's students, and any upcoming booking between you is canceled.\nWe want every parent on Student Babysitters to feel comfortable, so you don't need to give a reason. If something happened that we should know about, please report a concern to us as well.",
      "stop harass unwanted messages", [
        "Open [Parents](/parents) and select the parent.",
        "Scroll to the bottom of their page.",
        "Select **Block**, and then confirm."]],
    ["who-sees-my-home-address", "Who sees my home address?",
      "Only the parent of the student who's coming to your home, and only after they accept your booking. Before they accept, they only see your town and ZIP code, so they can decide whether your home is close enough for their student.\nIf your student is the one babysitting, other parents never see your address. They only see about how many miles away you live.",
      "street location private where live", [
        "Open [Profile](/account) to see or change the address you gave us.",
        "Read the [Privacy Policy](/privacy) for who sees it and when."]],
    ["can-i-hide-my-last-name", "Can I hide my last name?",
      "Yes. We show full names by default because it helps parents recognize each other from school, but you can choose to show only your first name and last initial.\nThere's one exception. Once you and another parent are making plans for a booking, you'll see each other's full names, since you should both know who you're making plans with.",
      "full name initial private", [
        "Open [Profile](/account).",
        "Check **Show other parents only my first name and last initial**.",
        "Select **Save**."]],
  ] },
  { id: "account", name: "Your account", items: [
    ["can-both-parents-use-the-account", "Can both parents use the account?",
      "Yes, and we recommend it, since either of you can answer when another parent sends a request. You add the other parent's name and email address in your profile, and we'll send them an email asking them to join your account.\nYou'll each sign in with your own email address and see the same bookings, messages and students. Neither of you needs to share a password, because we don't use them.",
      "spouse husband wife partner share co-parent two mom dad", [
        "Open [Profile](/account).",
        "Scroll to **Parents** and select **Add a parent**.",
        "Enter their name and email address.",
        "Select **Send invitation**."]],
    ["how-do-i-add-or-correct-a-school", "How do I add or correct a school?",
      "When you join, you tell us which schools your kids go to, along with groups like a sports league or a place of worship. That's how we show you other parents you may already know. If your kids are homeschooled, not in school yet, or you'd prefer not to say, you can choose that instead.\nYou can change your schools and groups at any time. If your school isn't on our list, you can add it yourself and start using it right away. If something about a school looks wrong, send us a note and we'll fix it.",
      "missing school not listed church group league grade kid", [
        "Open [Kids and schools](/kids).",
        "Select **Edit** next to your kid to change their school.",
        "For any other school or group, use **Add a school or group**. If it's not on the list, select **Not listed** to add it."]],
    ["how-do-i-say-which-parents-i-know", "How do I say which parents I know?",
      "We'll show you a list of parents you may know, based on your kids' schools and the other parents you know, and you check off the parents you know. You can also search for someone by first and last name.\nThis is the heart of Student Babysitters. When two families know each other, each family can see the full page for the other family's students, including their first name and the dates they're available. The other parents they know can see your student's full page too, and the other parents you know can see theirs. It's how you find out that a parent you see at drop off has an older kid who babysits.",
      "connect friend connection add contact find people", [
        "Open [Parents](/parents).",
        "Select **Know them?** next to each parent you know.",
        "To find someone else, search for their first and last name."]],
    ["how-do-i-invite-another-parent", "How do I invite another parent?",
      "Any member can invite another parent with just their email address. We'll send them an email that says it's from you, and they can join right away without going on the waitlist.\nThe more families you know on Student Babysitters, the easier it is to find a babysitter you're comfortable with, so your class chat and your neighbors are a great place to start.",
      "refer friend invitation send", [
        "Open [Invitations](/parents/invitations).",
        "Enter their name and email address.",
        "Select **Send invitation**."]],
    ["how-do-i-get-fewer-emails", "How do I get fewer emails?",
      "You decide which emails we send you. You can turn off one kind at a time (e.g. booking reminders) or all of them at once. There's also an unsubscribe link at the bottom of every email.\nThere are a few we always send because another family is counting on you, like when a booking is canceled or someone asks to change the date. The codes you use to sign in are always sent too.",
      "unsubscribe stop notifications settings too many turn off", [
        "Open [Emails](/emails).",
        "Turn off each kind of email you don't want.",
        "To stop all of them at once, select **Unsubscribe from all other emails**."]],
    ["how-do-i-delete-my-account", "How do I delete my account?",
      "You can delete your account from your profile at any time, and you don't need to ask us. It removes your account, your student's page and your messages, and cancels any upcoming bookings.\nIf you only want to take a break, you can pause your student's page and turn off your emails instead, and everything will still be there when you come back.",
      "close remove cancel account leave erase data", [
        "Open [Profile](/account).",
        "Scroll to **Delete your account**.",
        "Select **Delete account**, and then confirm."]],
    ["is-there-an-app", "Is there an app?",
      "Not yet. Student Babysitters works in the browser on your phone, tablet or computer, so there's nothing to download.\nIf you'd like it to feel more like an app, you can add it to your Home Screen from your phone's browser and open it from there.",
      "iphone android ios ipad download mobile app store google play", [
        "Open Student Babysitters in the browser on your phone.",
        "On an iPhone, tap **Share** and then **Add to Home Screen**.",
        "On an Android phone, open the browser's menu and tap **Add to Home screen**."]],
    ["who-runs-student-babysitters", "Who runs Student Babysitters?",
      "Student Babysitters is run by On The Vine Media, LLC, a small company in Brooklyn, New York. It was started by a parent who wanted an easier way for families at the same schools to help each other out.\nIf you have a question or an idea, please write to us. We'd love to hear from you!",
      "company owner behind about us made", [
        "Open [Contact us](/contact).",
        "Choose what it's about and write your question.",
        "Select **Send my question**. We'll reply by email."]],
  ] },
].map((g) => ({ ...g, items: g.items.map(([id, q, a, also, steps]) => ({ id, q, a, also, steps })) }));
const ALL = GROUPS.flatMap((g) => g.items);
for (const g of GROUPS) g.all = [...g.items, ...(g.also || []).map((id) => ALL.find((x) => x.id === id))];

// Words that say nothing about what is asked.
const SMALL = new Set("a about after all am an and any are as at be been before but by can cannot could did do does dont for from get got had has have having he hello help hi how i id if im in into is isnt it its just know let like me my need new now of on one or our out please question she so some someone student students sitter sitters babysit babysits babysitting babysitter babysitters thank thanks that the their them then there they this to too up us use using want was way we what when where which who why will with would you your".split(" "));
// Different words for one thing.
const SAME = {};
for (const line of ["cancel canceled cancelled cancellation cancelation canceling", "pay paid payment venmo zelle cash paypal", "price rate cost fee charge much", "login signin password", "waitlist waiting waited wait", "book hire reserve", "kid child children son daughter",
  "mom mother dad father parent mothers", "photo picture pic image", "delete close erase", "change reschedule move edit switch", "review referral reference recommendation", "background vetted verified screened check", "invite invitation", "message write", "phone number",
  "calendar availability available schedule", "school schools", "email mail emails", "free", "teen teenager", "second spouse husband wife partner", "report complain complaint concern", "address street"]) {
  const [first, ...rest] = line.split(" ");
  for (const w of rest) SAME[w] = first;
}
const stem = (w) => (w.length > 4 ? w.replace(/(?:ies)$/, "y").replace(/(?:ing|ed|es|s)$/, "") : w.length > 3 ? w.replace(/s$/, "") : w);
/** The one word used here for it and others like it, also with a typing mistake in it. */
const plain = (w) => SAME[w] || SAME[stem(w)] || (w.length > 6 && SAME[Object.keys(SAME).find((x) => near(x, w))]) || w;
/** What a text is about, as plain words. */
const wordsOf = (text) => [...new Set(text.replace(/<[^>]+>/g, " ").normalize("NFKD").toLowerCase().replace(/[\u0300-\u036f'\u2019]/g, "")
  .replace(/\b(?:is )?(?:it|this|the site) free\b/g, "commission").replace(/\b(?:log|sign)(?:ging|ed|ing)?[ -]?in\b/g, "login").replace(/\bwait(?:ing)?[ -]list\b/g, "waitlist").split(/[^a-z0-9]+/)
  .filter((w) => w.length > 1 && !SMALL.has(w)).map((w) => stem(plain(w))))];

const INDEX = ALL.map((item) => ({ item, q: wordsOf(item.q), also: wordsOf(item.also), a: wordsOf(item.a) }));
const seenIn = new Map();
for (const x of INDEX) for (const w of new Set([...x.q, ...x.also, ...x.a])) seenIn.set(w, (seenIn.get(w) || 0) + 1);
const weight = (w) => Math.log(1 + INDEX.length / (seenIn.get(w) || 1));

/** Whether two words are one letter apart, which is most typing mistakes, counting two letters swapped as one. */
function near(a, b) {
  if (Math.min(a.length, b.length) < 5 || Math.abs(a.length - b.length) > 1) return false;
  let i = 0;
  while (i < a.length && a[i] === b[i]) i++;
  const [x, y] = [a.slice(i), b.slice(i)];
  return x.slice(1) === y || x === y.slice(1) || x.slice(1) === y.slice(1) || (x[0] === y[1] && x[1] === y[0] && x.slice(2) === y.slice(2));
}
const has = (list, w) => (list.includes(w) ? 1 : list.some((x) => near(x, w) || (w.length > 3 && x.startsWith(w))) ? 0.8 : 0);

/** How well each question answers a few words, from 0 to 1. */
function score(words) {
  // A word that is nowhere here still counts against a match, or one common word in a sentence about something else would do.
  const known = words.map((w) => [w, seenIn.has(w) || [...seenIn.keys()].some((x) => near(x, w) || (w.length > 3 && x.startsWith(w)))]);
  const total = known.reduce((n, [w, is]) => n + (is ? weight(w) : 2.4), 0);
  return INDEX.map((x) => ({ item: x.item, n: words.reduce((n, w) => n + weight(w) * Math.max(has(x.q, w), 0.85 * has(x.also, w), 0.3 * has(x.a, w)), 0) / (total || 1) }));
}

/** The questions that most likely answer a text, best first, or none. A long text is taken a sentence at a time. */
function find(text, most = 5) {
  const best = new Map();
  for (const part of [text, ...text.split(/[.!?\n]+/)]) {
    const words = wordsOf(part);
    if (!words.length) continue;
    for (const { item, n } of score(words)) if (n > (best.get(item) || 0)) best.set(item, n);
  }
  const found = [...best].sort((a, b) => b[1] - a[1]);
  const top = found.length ? found[0][1] : 0;
  return top < 0.42 ? [] : found.filter(([, n]) => n >= Math.max(0.36, top * 0.6)).slice(0, most).map(([item]) => item);
}

const listOf = (items) => '<ul class="ask-list">' + items.map((x) => '<li><a href="/help/' + x.id + '">' + x.q + "</a></li>").join("") + "</ul>";

const paragraphs = (x) => x.a.split("\n").map((p) => "<p>" + p + "</p>").join("");
// Pages anyone can read. The rest a guest sees in the demo, which needs no account.
const OPEN = ["/join", "/login", "/contact", "/privacy", "/terms"];
/** How to do it on the site, a step at a time. A member is not told how to join or log in. */
function stepsOf(x, guest) {
  const to = [...x.steps.join(" ").matchAll(/\]\(([^)]+)\)/g)].map((m) => m[1]);
  if (!guest && to.some((href) => ["/join", "/login"].includes(href))) return "";
  const demo = guest && to.some((href) => !OPEN.includes(href));
  const line = (s) => s.replace(/\*\*(.+?)\*\*/g, "<strong>$1</strong>").replace(/\[(.+?)\]\((.+?)\)/g, (_, name, href) => '<a href="' + (guest && !OPEN.includes(href) ? "/demo" : "") + href + '">' + name + "</a>");
  return '<section class="how"><h2>' + (demo ? "View it in the demo" : to.every((href) => OPEN.includes(href)) ? "Step by step" : "View it on the site") + "</h2><ol>" + x.steps.map((s) => "<li>" + line(s) + "</li>").join("") + "</ol>" +
    (demo ? '<p class="tip"><strong>Note:</strong> The demo has sample families, so you can look around without an account.</p>' : "") + "</section>";
}

/** A page under /help, or nothing for an address that is not one: its title, what a search engine says under it, and what goes below the search. */
function page(id, icon = () => "", guest = true) {
  const back = '<a class="to-help" href="/help">' + icon("back") + "Help</a>";
  if (!id) return { title: "Help", about: "Answers for parents who need a babysitter, and for parents whose student babysits.",
    html: '<div class="sides">' + GROUPS.filter((g) => g.photo).map((g) => '<section><h2><a href="/help/' + g.id + '">' + g.name + '</a></h2><div class="side"><img src="' + g.photo + '" alt="" width="1200" height="600"><div>' + listOf(g.items.slice(0, 5)) +
      '<a class="view-more" href="/help/' + g.id + '">View more<span class="sr"> under ' + g.name + "</span>" + icon("right") + "</a></div></div></section>").join("") + "</div>" };
  const group = GROUPS.find((g) => g.photo && g.id === id);
  if (group) return { title: group.name, about: group.items.slice(0, 3).map((x) => x.q).join(" "), html: back + "<h1>" + group.name + "</h1>" + listOf(group.all) };
  const one = ALL.find((x) => x.id === id);
  if (!one) return null;
  const text = one.a.replace(/\n/g, " ");
  const { items, id: side, name, photo } = GROUPS.find((g) => g.items.includes(one));
  const at = items.indexOf(one);
  const step = (x, way, says) => (x ? '<a class="' + way + '" href="/help/' + x.id + '">' + (way === "prior" ? icon("back") : "") + "<span><small>" + says + "</small>" + x.q + "</span>" + (way === "next" ? icon("right") : "") + "</a>" : "");
  return { title: one.q, about: text.length > 155 ? text.slice(0, 155).replace(/\s+\S*$/, "") + "..." : text,
    html: '<div class="article"><nav class="path" aria-label="Where this is"><a href="/help">Help</a>' + (photo ? icon("right") + '<a href="/help/' + side + '">' + name + "</a>" : "") + "</nav><article><h1>" + one.q + '</h1><div class="answer">' + paragraphs(one) + "</div>" + stepsOf(one, guest) + "</article>" +
      '<nav class="turn" aria-label="More questions">' + step(items[at - 1], "prior", "Back") + step(items[at + 1], "next", "Next") + "</nav>" +
      '<section class="more-help"><h2>Need more help?</h2><a href="/contact">' + icon("envelope") + "<span><strong>Contact us</strong><small>Send us your question and we'll reply by email.</small></span>" + icon("right") + "</a></section></div>" };
}

const seek = (text = "", icon = () => "") => '<form class="seek" role="search" novalidate><label class="big-find"><span class="sr">Search for an answer</span>' + icon("sitters") +
  '<input type="search" name="ask" maxlength="200" autocomplete="off" placeholder="Ask a question" value="' + text + '"></label><button class="btn primary" type="submit">Search</button></form>';
/** The search over a page. text is what was searched for, made safe already. */
const around = (id, html, text, icon) => '<div class="band' + (id ? " slim" : "") + '">' + (id ? "" : "<h1>How can we help?</h1>") + seek(text, icon) + '</div><div class="block">' + html + "</div>";

globalThis.studentBabysittersHelp = { around, sides: GROUPS.filter((g) => g.photo), all: ALL, find, listOf, page };
})();
