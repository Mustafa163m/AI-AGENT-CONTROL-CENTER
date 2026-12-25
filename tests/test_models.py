from agent.models import TaskRequest
def test_defaults():
    assert TaskRequest(prompt="Do research").max_steps==8
def test_max_steps():
    assert TaskRequest(prompt="Do work",max_steps=3).max_steps==3
