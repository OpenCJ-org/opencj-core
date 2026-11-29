ambientRotate(targetname, time, plane, amount)
{
	//time = 50 / (speed / 100);
	objects = getEntArray(targetname, "targetname");
	for(i = 0; i < objects.size; i++) {
		objects[i] thread rotate(amount, time, plane);
	}
}

ambientHover(targetname, time, plane, amount, transition)
{
	objects = getEntArray(targetname, "targetname");
	for(i = 0; i < objects.size; i++) {
		objects[i] thread move(amount, time, plane, transition);
	}
}

rotate(amount, time, plane)
{
	while(true) {
		switch(plane)
		{
			case "yaw":
				self rotateYaw(amount,time);
				break;
			case "roll":
				self rotateRoll(amount,time);
				break;
			case "pitch":
				self rotatePitch(amount,time);
				break;
		}
		// Linear rotation keeps the same speed without restarting every frame.
        wait time;
	}
}

move(amount, time, plane, transition)
{
	while(true) {
		switch(plane)
		{
			case "x":
				self movex(amount, time, transition, transition);
				self waittill ("movedone");
				self movex(0 - amount, time, transition, transition);
				self waittill ("movedone");
				break;
			case "y":
				self movey(amount, time, transition, transition);
				self waittill ("movedone");
				self movey(0 - amount, time, transition, transition);
				self waittill ("movedone");
				break;
			case "z":
				self movez(amount, time, transition, transition);
				self waittill ("movedone");
				self movez(0 - amount, time, transition, transition);
				self waittill ("movedone");
				break;
		}
	}
}
