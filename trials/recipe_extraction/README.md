# Recipe extraction trial

Tests whether a local model in LM Studio can turn a cooking video's description or captions
into the fields Kitchen Curator stores (`docs/recipe-interchange-v1.md`). Nothing here is
part of the app.

On the Mac that runs the model, load it in LM Studio, start the server from the Developer
tab, then:

```
python3 trials/recipe_extraction/run_trial.py
```

`cases.json` holds ten invented texts with answer keys. They cover tidy lists, spoken captions,
a speaker correcting a mistake, missing amounts, a recipe that is only on a website, and a
video that is not a recipe.

The model passes if it finds at least 95% of ingredients, gets 95% of amounts and 90% of units
right, and makes no invented ingredients, unusable answers or recipe / not-a-recipe mistakes.
These marks were set before the first run. Ten invented cases can rule a model out, but a pass
still needs checking against real videos.
