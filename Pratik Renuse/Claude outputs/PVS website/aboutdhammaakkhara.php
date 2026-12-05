<?php
include 'header.php';
?>
<div class="container" style="border-top: 5px solid #5fc7ff;">
     <div class="col span_2_of_2 tac">  <h2>About Dhamma Akkhara Vipassana Center in Jambhe</h2></div>
    <div class="section group">

        <div class="col span_2_of_4">

<!--        Add centre photos to Content/images/AboutDhammaAkkhara/ and uncomment this block.
            <div class="section group">
                <div class="col span_3_of_3">
                    <div class="carousel">
                        <div class="inner">
                            <div class="slide active">
                                <img src="Content/images/AboutDhammaAkkhara/001_Dhammahall.JPG" alt=""/>
                            </div>
                            <div class="slide">
                                <img src="Content/images/AboutDhammaAkkhara/002_Residence.JPG" alt=""/>
                            </div>
                            <div class="slide">
                                <img src="Content/images/AboutDhammaAkkhara/003_Campus.JPG" alt=""/>
                            </div>
                        </div>
                        <div class="arrow arrow-left"></div>
                        <div class="arrow arrow-right"></div>
                    </div>
                </div>
            </div>
-->

            <div class="section group">
                <div class="col span_3_of_3">
                    <div>

                        <div>
                            <p style="border-bottom: 1px solid #118bce;line-height:20px">
                                Dhamma Akkhara, meaning "a syllable of Dhamma" in Pali, is a Vipassana meditation
                                centre for teenagers at Jambhe, Pune.</p> <br>
                            <p style="border-bottom: 1px solid #118bce;line-height:20px">
                                It is about 29 km from Pune Airport and 25 km from Pune Railway Station. The centre
                                was donated to Pune Vipassana Samiti (PVS).</p><br>
                            <p style="border-bottom: 1px solid #118bce;line-height:20px">
                                It holds seven-day residential courses for teenagers in Vipassana meditation as taught
                                by S.N. Goenka, in the tradition of Sayagyi U Ba Khin.</p><br>
                            <p style="border-bottom: 1px solid #118bce;line-height:20px">
                                Courses for boys and girls are held separately, alternating through the year, and are
                                conducted in Hindi and English.</p><br>
                        </div>
                        <div class="section group">
                <div class="col span_2_of_2">
                    <div>
                        <h3>Contact Details</h3>
                    </div>
                      <div>
                                <lable>Dhamma Akkhara</lable>
                                <p>Teenager Center, Akshara Vidyalaya Campus,<br/>
                                    Sangavade-Nere Road, Jambhe,<br/>
                                    Pune - 411033<br/>
                                    Maharashtra, India<br/>
                                    Phone: (+91) 92250 12935<br/>
                                    E-Mail: <a href="mailto:reg.akkhara@vridhamma.org">reg.akkhara@vridhamma.org</a>
                                </p><br/>
                    </div>
                </div>
            </div>
                    </div>
                </div>
            </div>
        </div>
        <div class="col span_2_of_4">

            <div class="section group">
                <div class="col span_2_of_2">
                    <div>
                        <h3>Teenager Courses</h3>
                    </div>
                    <div>
                        <ul style="list-style-type: none;">
                            <li>1.) Seven-day residential course for teenagers.</li>
                            <li>2.) Age: 15 years complete to 19 years complete on the course start date. The exact birthdate window is given with each course on the schedule.</li>
                            <li>3.) Separate courses for boys and girls.</li>
                            <li>4.) Courses are conducted in Hindi and English.</li>
                            <li>5.) Applications open about three months before the course start date.</li>
                            <li>6.) The application form must be filled with full details and approved by a parent or guardian.</li>
                        </ul>
                        <p>Course schedule and application: <a href="https://schedule.vridhamma.org/courses/akkhara" target="_blank">schedule.vridhamma.org/courses/akkhara</a></p>
                        <p>Courses at Dhamma Akkhara are only for teenagers. Adults wishing to attend a 10-day course are requested to apply to Dhamma Punna (Swargate) or Dhammananda (Markal).</p>
                    </div>
                </div>
            </div>

            <div class="section group">
                <div class="col span_2_of_2">
                    <div>
                        <h3>Location & Transport</h3>
                    </div>
                    <div>
                        <p>
                            DHAMMA AKKHARA is located in the Akshara Vidyalaya campus on Sangavade-Nere Road, Jambhe, 25 km from Pune railway station and 29 km from the airport.</p>
                        <p><a href="https://maps.app.goo.gl/dJDZ5rKvaeF4tt7T6" target="_blank">Open location in Google Maps</a></p>
                        <p>All course students must reach the Vipassana centre on time on the day the course commences.</p>
                    </div>
                    <div id="map" class="a12" style="height:300px;"></div>
                </div>
            </div>
        </div>
    </div>
</div>

<?php
include 'footer.php';
?>

<!--Google map api-->
<style type="text/css">
    .a12{ height: 100%; margin: 0; padding: 0; }
    #map { height: 100%; }
</style>

<script type="text/javascript">
    function initMap() {
        var myLatLng = {lat: 18.6368385, lng: 73.7172739};

        var map = new google.maps.Map(document.getElementById('map'), {
            zoom: 14,
            center: myLatLng
        });

        var marker = new google.maps.Marker({
            position: myLatLng,
            map: map
        });
    }
</script>
<script async defer
        src="https://maps.googleapis.com/maps/api/js?key=AIzaSyA0Oi47roKLgfI23qii9gSpqDze7TafDWQ&callback=initMap">
</script>
<!--Google Map API End-->

<script>
    var args = {
        arrowRight: '.arrow-right', //A jQuery reference to the right arrow
        arrowLeft: '.arrow-left', //A jQuery reference to the left arrow
        speed: 1000, //The speed of the animation (milliseconds)
        slideDuration: 8000, //The amount of time between animations (milliseconds)
        showIndicators: 'true',
        name: '.carousel'
    };
    $('.carousel').MySlider(args);
</script>

</body>
</html>
