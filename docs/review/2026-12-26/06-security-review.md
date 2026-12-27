# Security review

One separate reviewer, on the code as it would ship, with a new parent's
eyes on House info first. Nothing high.

| What could be done | How bad | Ended |
| --- | --- | --- |
| a sitter's parent who is blocked right after a sit still reads house info, the address and the phone number that day | Medium | fixed, with a test |
| the order of a list gives away a last name that is held back | Medium | fixed, with a test |
| typing a waiting parent's email on your own student's link shows you their full name | Medium | fixed, with a test |
| a sign-in link of the attacker's own puts a parent in the attacker's account, and nothing says whose it is | Low | fixed: the page says who is signed in, with Not you |
| an address mistyped for a second parent could already read house info before agreeing | Low | fixed, with a test |
| a stranger can use up someone's sign-in emails for a day | Low | answered: Turnstile stands in front of it, and whoever is signed in is not affected |

What was tried and held is in [security.md](../../security.md).
